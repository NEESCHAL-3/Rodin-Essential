use crate::ffi::{
    AAsset_close, AAsset_getLength64, AAsset_read, AAssetManager, AAssetManager_open,
    ANativeActivity,
};
use crate::logging::{c_string, log_str};
use core::ffi::c_int;
use std::ffi::CString;
use std::fs::{File, create_dir_all};
use std::io::Write;
use std::path::{Path, PathBuf};

const AASSET_MODE_STREAMING: c_int = 2;

fn read_asset(manager: *mut AAssetManager, name: &str) -> Result<Vec<u8>, String> {
    let c_name = CString::new(name).map_err(|_| format!("invalid asset name: {name}"))?;

    let asset = unsafe { AAssetManager_open(manager, c_name.as_ptr(), AASSET_MODE_STREAMING) };

    if asset.is_null() {
        return Err(format!("asset not found: {name}"));
    }

    let length = unsafe { AAsset_getLength64(asset) };
    if length < 0 {
        unsafe { AAsset_close(asset) };
        return Err(format!("invalid asset length: {name}"));
    }

    let mut data = vec![0u8; length as usize];
    let mut offset = 0usize;

    while offset < data.len() {
        let read = unsafe {
            AAsset_read(
                asset,
                data.as_mut_ptr().add(offset).cast(),
                data.len() - offset,
            )
        };

        if read <= 0 {
            break;
        }

        offset += read as usize;
    }

    unsafe { AAsset_close(asset) };

    data.truncate(offset);

    if offset != length as usize {
        return Err(format!(
            "short asset read: {name} expected={} got={offset}",
            length
        ));
    }

    Ok(data)
}

fn asset_length(manager: *mut AAssetManager, name: &str) -> Result<u64, String> {
    let c_name = CString::new(name).map_err(|_| format!("invalid asset name: {name}"))?;
    let asset = unsafe { AAssetManager_open(manager, c_name.as_ptr(), AASSET_MODE_STREAMING) };

    if asset.is_null() {
        return Err(format!("asset not found: {name}"));
    }

    let length = unsafe { AAsset_getLength64(asset) };
    unsafe { AAsset_close(asset) };

    if length < 0 {
        Err(format!("invalid asset length: {name}"))
    } else {
        Ok(length as u64)
    }
}

fn cached_file_matches_asset(manager: *mut AAssetManager, name: &str, path: &Path) -> bool {
    let Ok(expected_length) = asset_length(manager, name) else {
        return false;
    };
    let Ok(metadata) = std::fs::metadata(path) else {
        return false;
    };

    metadata.is_file() && metadata.len() == expected_length
}

fn write_file(path: &Path, data: &[u8]) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        create_dir_all(parent).map_err(|e| format!("mkdir {}: {e}", parent.display()))?;
    }

    let mut file = File::create(path).map_err(|e| format!("create {}: {e}", path.display()))?;

    file.write_all(data)
        .map_err(|e| format!("write {}: {e}", path.display()))
}

pub(super) fn prepare_runtime_files(
    activity: *mut ANativeActivity,
) -> Result<(CString, CString, CString), String> {
    if activity.is_null() {
        return Err("activity is null".to_string());
    }

    let internal = unsafe { (*activity).internal_data_path };
    let manager = unsafe { (*activity).asset_manager };

    if internal.is_null() || manager.is_null() {
        return Err("NativeActivity paths/assets unavailable".to_string());
    }

    let base = PathBuf::from(c_string(internal)).join("rodin_flutter");
    let assets_dir = base.join("flutter_assets");
    let cache_dir = base.join("cache");
    let icu_path = base.join("icudtl.dat");
    let stamp_path = base.join(".assets_stamp");

    create_dir_all(&assets_dir).map_err(|e| format!("mkdir {}: {e}", assets_dir.display()))?;
    create_dir_all(&cache_dir).map_err(|e| format!("mkdir {}: {e}", cache_dir.display()))?;

    let index = String::from_utf8(read_asset(manager, "flutter_assets.index")?)
        .map_err(|e| format!("flutter_assets.index UTF-8: {e}"))?;
    let packaged_stamp = read_asset(manager, "rodin_runtime.stamp")?;
    let required_assets: Vec<&str> = index
        .lines()
        .map(str::trim)
        .filter(|relative| !relative.is_empty())
        .collect();

    let stamp_matches = match std::fs::read(&stamp_path) {
        Ok(existing_stamp) => existing_stamp == packaged_stamp,
        Err(_) => false,
    };
    let files_complete = stamp_matches
        && cached_file_matches_asset(manager, "icudtl.dat", &icu_path)
        && required_assets.iter().all(|relative| {
            let asset_name = format!("flutter_assets/{relative}");
            cached_file_matches_asset(manager, &asset_name, &assets_dir.join(relative))
        });
    let needs_extract = !files_complete;

    if needs_extract {
        let mut copied = 0usize;

        for relative in &required_assets {
            let asset_name = format!("flutter_assets/{relative}");
            let data = read_asset(manager, &asset_name)?;
            write_file(&assets_dir.join(relative), &data)?;
            copied += 1;
        }

        let icu = read_asset(manager, "icudtl.dat")?;
        write_file(&icu_path, &icu)?;
        write_file(&stamp_path, &packaged_stamp)?;

        log_str(&format!(
            "runtime assets extracted: files={copied} icu={} bytes",
            icu.len()
        ));
    } else {
        log_str(&format!(
            "runtime assets cache hit: files={} icu={}",
            required_assets.len(),
            std::fs::metadata(&icu_path).map_or(0, |metadata| metadata.len())
        ));
    }

    let assets_c = CString::new(assets_dir.to_string_lossy().as_bytes())
        .map_err(|_| "assets path contains NUL".to_string())?;
    let icu_c = CString::new(icu_path.to_string_lossy().as_bytes())
        .map_err(|_| "ICU path contains NUL".to_string())?;
    let cache_c = CString::new(cache_dir.to_string_lossy().as_bytes())
        .map_err(|_| "cache path contains NUL".to_string())?;

    Ok((assets_c, icu_c, cache_c))
}
