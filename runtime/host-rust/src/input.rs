use crate::activity::{HostState, input_engine};
use crate::back_navigation::rodin_back_finish_handled;
use crate::ffi::{
    AInputEvent, AInputEvent_getType, AInputQueue, AInputQueue_attachLooper,
    AInputQueue_detachLooper, AInputQueue_finishEvent, AInputQueue_getEvent,
    AInputQueue_preDispatchEvent, ALooper, ALooper_pollOnce, ALooper_prepare, ALooper_wake,
    AMotionEvent_getAction, AMotionEvent_getEventTime, AMotionEvent_getPointerCount,
    AMotionEvent_getPointerId, AMotionEvent_getPressure, AMotionEvent_getX, AMotionEvent_getY,
    ANativeActivity, FlutterEngineSendPointerEvent,
};
use crate::flutter_layout::{
    FLUTTER_POINTER_EVENT_SIZE, OFF_POINTER_BUTTONS, OFF_POINTER_DEVICE, OFF_POINTER_DEVICE_KIND,
    OFF_POINTER_PHASE, OFF_POINTER_PRESSURE, OFF_POINTER_PRESSURE_MAX, OFF_POINTER_PRESSURE_MIN,
    OFF_POINTER_SCROLL_X, OFF_POINTER_SCROLL_Y, OFF_POINTER_SIGNAL_KIND, OFF_POINTER_STRUCT_SIZE,
    OFF_POINTER_TIMESTAMP, OFF_POINTER_VIEW_ID, OFF_POINTER_X, OFF_POINTER_Y, put_f64, put_i32,
    put_i64, put_usize,
};
use crate::logging::log_str;
use core::ffi::{c_int, c_void};
use core::ptr;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, mpsc};
use std::thread::JoinHandle;
use std::time::Duration;

const ALOOPER_PREPARE_ALLOW_NON_CALLBACKS: c_int = 1;
const INPUT_LOOPER_IDENT: c_int = 1;

pub(super) const AINPUT_EVENT_TYPE_KEY: i32 = 1;
const AINPUT_EVENT_TYPE_MOTION: i32 = 2;

const AMOTION_EVENT_ACTION_MASK: i32 = 0xff;
const AMOTION_EVENT_ACTION_POINTER_INDEX_MASK: i32 = 0xff00;
const AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT: i32 = 8;
const AMOTION_EVENT_ACTION_DOWN: i32 = 0;
const AMOTION_EVENT_ACTION_UP: i32 = 1;
const AMOTION_EVENT_ACTION_MOVE: i32 = 2;
const AMOTION_EVENT_ACTION_CANCEL: i32 = 3;
const AMOTION_EVENT_ACTION_POINTER_DOWN: i32 = 5;
const AMOTION_EVENT_ACTION_POINTER_UP: i32 = 6;

const FLUTTER_POINTER_CANCEL: i32 = 0;
const FLUTTER_POINTER_UP: i32 = 1;
const FLUTTER_POINTER_DOWN: i32 = 2;
const FLUTTER_POINTER_MOVE: i32 = 3;
const FLUTTER_POINTER_ADD: i32 = 4;
const FLUTTER_POINTER_REMOVE: i32 = 5;
const FLUTTER_POINTER_SIGNAL_NONE: i32 = 0;
const FLUTTER_POINTER_DEVICE_TOUCH: i32 = 2;

pub(super) struct InputWorker {
    queue: usize,
    stop: Arc<AtomicBool>,
    looper: Arc<AtomicUsize>,
    thread: JoinHandle<()>,
}

unsafe fn send_touch_pointer(
    state: *mut HostState,
    motion_event: *const AInputEvent,
    pointer_index: usize,
    phase: i32,
) -> bool {
    let engine = input_engine(state);

    if engine == 0 || motion_event.is_null() {
        return false;
    }

    let pointer_count = unsafe { AMotionEvent_getPointerCount(motion_event) };
    if pointer_index >= pointer_count {
        return false;
    }

    let timestamp_ns = unsafe { AMotionEvent_getEventTime(motion_event) };
    let timestamp_us = if timestamp_ns > 0 {
        (timestamp_ns as usize) / 1000
    } else {
        0
    };

    let x = unsafe { AMotionEvent_getX(motion_event, pointer_index) } as f64;
    let y = unsafe { AMotionEvent_getY(motion_event, pointer_index) } as f64;
    let device = unsafe { AMotionEvent_getPointerId(motion_event, pointer_index) };
    let pressure = unsafe { AMotionEvent_getPressure(motion_event, pointer_index) } as f64;

    let mut pointer = vec![0u8; FLUTTER_POINTER_EVENT_SIZE];

    put_usize(
        &mut pointer,
        OFF_POINTER_STRUCT_SIZE,
        FLUTTER_POINTER_EVENT_SIZE,
    );
    put_i32(&mut pointer, OFF_POINTER_PHASE, phase);
    put_usize(&mut pointer, OFF_POINTER_TIMESTAMP, timestamp_us);
    put_f64(&mut pointer, OFF_POINTER_X, x);
    put_f64(&mut pointer, OFF_POINTER_Y, y);
    put_i32(&mut pointer, OFF_POINTER_DEVICE, device);
    put_i32(
        &mut pointer,
        OFF_POINTER_SIGNAL_KIND,
        FLUTTER_POINTER_SIGNAL_NONE,
    );
    put_f64(&mut pointer, OFF_POINTER_SCROLL_X, 0.0);
    put_f64(&mut pointer, OFF_POINTER_SCROLL_Y, 0.0);
    put_i32(
        &mut pointer,
        OFF_POINTER_DEVICE_KIND,
        FLUTTER_POINTER_DEVICE_TOUCH,
    );
    put_i64(&mut pointer, OFF_POINTER_BUTTONS, 0);
    put_i64(&mut pointer, OFF_POINTER_VIEW_ID, 0);
    put_f64(&mut pointer, OFF_POINTER_PRESSURE, pressure);
    put_f64(&mut pointer, OFF_POINTER_PRESSURE_MIN, 0.0);
    put_f64(&mut pointer, OFF_POINTER_PRESSURE_MAX, 1.0);

    let result =
        unsafe { FlutterEngineSendPointerEvent(engine as *mut c_void, pointer.as_ptr().cast(), 1) };

    result == 0
}

unsafe fn handle_motion_event(state: *mut HostState, event: *mut AInputEvent) -> bool {
    let action = unsafe { AMotionEvent_getAction(event) };
    let masked = action & AMOTION_EVENT_ACTION_MASK;
    let pointer_count = unsafe { AMotionEvent_getPointerCount(event) };

    if pointer_count == 0 {
        return false;
    }

    let action_index = ((action & AMOTION_EVENT_ACTION_POINTER_INDEX_MASK)
        >> AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT) as usize;

    match masked {
        AMOTION_EVENT_ACTION_DOWN | AMOTION_EVENT_ACTION_POINTER_DOWN => {
            if action_index >= pointer_count {
                return false;
            }

            let add_ok =
                unsafe { send_touch_pointer(state, event, action_index, FLUTTER_POINTER_ADD) };
            let down_ok =
                unsafe { send_touch_pointer(state, event, action_index, FLUTTER_POINTER_DOWN) };

            if !state.is_null()
                && !unsafe { &*state }
                    .first_input_logged
                    .swap(true, Ordering::AcqRel)
            {
                let x = unsafe { AMotionEvent_getX(event, action_index) };
                let y = unsafe { AMotionEvent_getY(event, action_index) };
                log_str(&format!("INPUT_TOUCH=PASS action=DOWN x={x:.1} y={y:.1}"));
            }

            add_ok && down_ok
        }
        AMOTION_EVENT_ACTION_MOVE => {
            let mut ok = true;

            for index in 0..pointer_count {
                ok &= unsafe { send_touch_pointer(state, event, index, FLUTTER_POINTER_MOVE) };
            }

            ok
        }
        AMOTION_EVENT_ACTION_UP | AMOTION_EVENT_ACTION_POINTER_UP => {
            if action_index >= pointer_count {
                return false;
            }

            let up_ok =
                unsafe { send_touch_pointer(state, event, action_index, FLUTTER_POINTER_UP) };
            let remove_ok =
                unsafe { send_touch_pointer(state, event, action_index, FLUTTER_POINTER_REMOVE) };

            up_ok && remove_ok
        }
        AMOTION_EVENT_ACTION_CANCEL => {
            let mut ok = true;

            for index in 0..pointer_count {
                ok &= unsafe { send_touch_pointer(state, event, index, FLUTTER_POINTER_CANCEL) };
                ok &= unsafe { send_touch_pointer(state, event, index, FLUTTER_POINTER_REMOVE) };
            }

            ok
        }
        _ => false,
    }
}

fn input_worker_main(
    queue_value: usize,
    state_value: usize,
    stop: Arc<AtomicBool>,
    looper_slot: Arc<AtomicUsize>,
    ready: mpsc::Sender<bool>,
) {
    let queue = queue_value as *mut AInputQueue;
    let state = state_value as *mut HostState;

    if queue.is_null() || state.is_null() {
        let _ = ready.send(false);
        return;
    }

    unsafe {
        let looper = ALooper_prepare(ALOOPER_PREPARE_ALLOW_NON_CALLBACKS);

        if looper.is_null() {
            log_str("INPUT_QUEUE=FAIL looper=null");
            let _ = ready.send(false);
            return;
        }

        AInputQueue_attachLooper(queue, looper, INPUT_LOOPER_IDENT, None, ptr::null_mut());

        looper_slot.store(looper as usize, Ordering::Release);
        log_str("INPUT_QUEUE=READY");
        let _ = ready.send(true);

        while !stop.load(Ordering::Acquire) {
            let ident = ALooper_pollOnce(250, ptr::null_mut(), ptr::null_mut(), ptr::null_mut());

            if stop.load(Ordering::Acquire) {
                break;
            }

            if ident != INPUT_LOOPER_IDENT {
                continue;
            }

            loop {
                let mut event: *mut AInputEvent = ptr::null_mut();

                if AInputQueue_getEvent(queue, &mut event) < 0 {
                    break;
                }

                if event.is_null() {
                    break;
                }

                let event_type = AInputEvent_getType(event);

                if event_type == AINPUT_EVENT_TYPE_KEY
                    && AInputQueue_preDispatchEvent(queue, event) != 0
                {
                    continue;
                }

                let handled = if event_type == AINPUT_EVENT_TYPE_MOTION {
                    if handle_motion_event(state, event) {
                        1
                    } else {
                        0
                    }
                } else {
                    0
                };

                AInputQueue_finishEvent(
                    queue,
                    event,
                    rodin_back_finish_handled((event) as *const core::ffi::c_void, handled),
                );
            }
        }

        AInputQueue_detachLooper(queue);
        looper_slot.store(0, Ordering::Release);
        log_str("INPUT_QUEUE=STOPPED");
    }
}

pub(super) fn stop_input_worker(state: *mut HostState) {
    if state.is_null() {
        return;
    }

    let worker = {
        let mut guard = match unsafe { &*state }.input_worker.lock() {
            Ok(guard) => guard,
            Err(poisoned) => poisoned.into_inner(),
        };
        guard.take()
    };

    let Some(worker) = worker else {
        return;
    };

    worker.stop.store(true, Ordering::Release);

    let looper = worker.looper.load(Ordering::Acquire);
    if looper != 0 {
        unsafe {
            ALooper_wake(looper as *mut ALooper);
        }
    }

    match worker.thread.join() {
        Ok(()) => {
            log_str(&format!("input worker joined queue=0x{:x}", worker.queue));
        }
        Err(_) => {
            log_str("input worker join failed");
        }
    }
}

fn start_input_worker(state: *mut HostState, queue: *mut AInputQueue) {
    if state.is_null() || queue.is_null() {
        log_str("INPUT_QUEUE=FAIL null state/queue");
        return;
    }

    stop_input_worker(state);

    let stop = Arc::new(AtomicBool::new(false));
    let looper = Arc::new(AtomicUsize::new(0));
    let (ready_tx, ready_rx) = mpsc::channel();

    let thread_stop = Arc::clone(&stop);
    let thread_looper = Arc::clone(&looper);
    let queue_value = queue as usize;
    let state_value = state as usize;

    let thread = std::thread::spawn(move || {
        input_worker_main(
            queue_value,
            state_value,
            thread_stop,
            thread_looper,
            ready_tx,
        );
    });

    match ready_rx.recv_timeout(Duration::from_secs(1)) {
        Ok(true) => {
            let worker = InputWorker {
                queue: queue_value,
                stop,
                looper,
                thread,
            };

            let mut guard = match unsafe { &*state }.input_worker.lock() {
                Ok(guard) => guard,
                Err(poisoned) => poisoned.into_inner(),
            };
            *guard = Some(worker);
        }
        _ => {
            stop.store(true, Ordering::Release);

            let looper_value = looper.load(Ordering::Acquire);
            if looper_value != 0 {
                unsafe {
                    ALooper_wake(looper_value as *mut ALooper);
                }
            }

            let _ = thread.join();
            log_str("INPUT_QUEUE=FAIL worker-not-ready");
        }
    }
}

pub(super) unsafe extern "C" fn on_input_queue_created(
    activity: *mut ANativeActivity,
    queue: *mut AInputQueue,
) {
    log_str("native input queue created");

    if activity.is_null() {
        return;
    }

    let state = unsafe { (*activity).instance.cast::<HostState>() };
    start_input_worker(state, queue);
}

pub(super) unsafe extern "C" fn on_input_queue_destroyed(
    activity: *mut ANativeActivity,
    _queue: *mut AInputQueue,
) {
    log_str("native input queue destroyed");

    if activity.is_null() {
        return;
    }

    let state = unsafe { (*activity).instance.cast::<HostState>() };
    stop_input_worker(state);
}
