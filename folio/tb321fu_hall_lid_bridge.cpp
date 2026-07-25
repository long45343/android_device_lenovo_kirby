/*
 * Copyright (C) 2026 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#define LOG_TAG "tb321fu_hall_lid_bridge"

#include <android/log.h>
#include <android/looper.h>
#include <android/sensor.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <linux/uinput.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/time.h>
#include <unistd.h>

#include <atomic>
#include <string>

namespace {

constexpr int kHallSensorType = 33171002;
constexpr int kSensorIdent = 1;
constexpr float kDefaultThreshold = 0.5f;
constexpr int kSensorPollTimeoutMs = 1000;
constexpr useconds_t kUinputRegistrationDelayUs = 300000;
constexpr useconds_t kSensorRetryDelayUs = 5000000;

std::atomic_bool gStop(false);

void SignalHandler(int) {
    gStop = true;
}

bool Contains(const char* value, const char* needle) {
    return value != nullptr && strstr(value, needle) != nullptr;
}

bool IsHallSensor(const ASensor* sensor) {
    const char* name = ASensor_getName(sensor);
    const char* stringType = ASensor_getStringType(sensor);
    return ASensor_getType(sensor) == kHallSensorType ||
           Contains(stringType, "hall") ||
           Contains(name, "Hall Effect") ||
           Contains(name, "bu52053nvx");
}

const ASensor* FindHallSensor(ASensorManager* manager) {
    ASensorList sensorList = nullptr;
    int sensorCount = ASensorManager_getSensorList(manager, &sensorList);
    if (sensorCount <= 0 || sensorList == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "no sensors published");
        return nullptr;
    }

    const ASensor* fallback = nullptr;
    for (int i = 0; i < sensorCount; ++i) {
        const ASensor* sensor = sensorList[i];
        if (!IsHallSensor(sensor)) {
            continue;
        }

        __android_log_print(ANDROID_LOG_INFO, LOG_TAG,
                            "candidate sensor name=%s type=%d stringType=%s wakeup=%d",
                            ASensor_getName(sensor), ASensor_getType(sensor),
                            ASensor_getStringType(sensor), ASensor_isWakeUpSensor(sensor));
        if (ASensor_isWakeUpSensor(sensor)) {
            return sensor;
        }
        if (fallback == nullptr) {
            fallback = sensor;
        }
    }

    return fallback;
}

ASensorManager* WaitForSensorManager() {
    while (!gStop) {
        ASensorManager* manager = ASensorManager_getInstanceForPackage("");
        if (manager != nullptr) {
            return manager;
        }

        __android_log_print(ANDROID_LOG_WARN, LOG_TAG,
                            "ASensorManager unavailable; retrying");
        usleep(kSensorRetryDelayUs);
    }
    return nullptr;
}

const ASensor* WaitForHallSensor(ASensorManager* manager) {
    while (!gStop) {
        const ASensor* sensor = FindHallSensor(manager);
        if (sensor != nullptr) {
            return sensor;
        }

        __android_log_print(ANDROID_LOG_WARN, LOG_TAG,
                            "Hall sensor unavailable; retrying");
        usleep(kSensorRetryDelayUs);
    }
    return nullptr;
}

class UinputLid {
  public:
    ~UinputLid() {
        if (fd_ >= 0) {
            ioctl(fd_, UI_DEV_DESTROY);
            close(fd_);
        }
    }

    bool Init() {
        fd_ = TEMP_FAILURE_RETRY(open("/dev/uinput", O_WRONLY | O_NONBLOCK | O_CLOEXEC));
        if (fd_ < 0) {
            __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "open /dev/uinput failed: %s",
                                strerror(errno));
            return false;
        }

        if (TEMP_FAILURE_RETRY(ioctl(fd_, UI_SET_EVBIT, EV_SW)) < 0 ||
            TEMP_FAILURE_RETRY(ioctl(fd_, UI_SET_EVBIT, EV_SYN)) < 0 ||
            TEMP_FAILURE_RETRY(ioctl(fd_, UI_SET_SWBIT, SW_LID)) < 0) {
            __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "uinput ioctl setup failed: %s",
                                strerror(errno));
            return false;
        }

        uinput_user_dev device = {};
        snprintf(device.name, UINPUT_MAX_NAME_SIZE, "TB321FU Folio Lid");
        device.id.bustype = BUS_SPI;
        device.id.vendor = 0x17ef;
        device.id.product = 0x321f;
        device.id.version = 1;

        if (TEMP_FAILURE_RETRY(write(fd_, &device, sizeof(device))) !=
            static_cast<ssize_t>(sizeof(device))) {
            __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "uinput descriptor write failed: %s",
                                strerror(errno));
            return false;
        }

        if (TEMP_FAILURE_RETRY(ioctl(fd_, UI_DEV_CREATE)) < 0) {
            __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "UI_DEV_CREATE failed: %s",
                                strerror(errno));
            return false;
        }

        usleep(kUinputRegistrationDelayUs);
        return true;
    }

    bool Send(bool closed) {
        input_event events[2] = {};
        gettimeofday(&events[0].time, nullptr);
        events[0].type = EV_SW;
        events[0].code = SW_LID;
        events[0].value = closed ? 1 : 0;

        events[1].time = events[0].time;
        events[1].type = EV_SYN;
        events[1].code = SYN_REPORT;
        events[1].value = 0;

        ssize_t written = TEMP_FAILURE_RETRY(write(fd_, events, sizeof(events)));
        if (written != static_cast<ssize_t>(sizeof(events))) {
            __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "uinput event write failed: %s",
                                strerror(errno));
            return false;
        }
        return true;
    }

  private:
    int fd_ = -1;
};

struct Config {
    float threshold = kDefaultThreshold;
    bool invert = false;
};

Config ParseConfig(int argc, char** argv) {
    Config config;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--invert")) {
            config.invert = true;
        } else if (!strncmp(argv[i], "--threshold=", strlen("--threshold="))) {
            config.threshold = strtof(argv[i] + strlen("--threshold="), nullptr);
        } else {
            __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "ignoring unknown argument: %s",
                                argv[i]);
        }
    }
    return config;
}

int RunBridge(const Config& config) {
    ASensorManager* manager = WaitForSensorManager();
    if (manager == nullptr) {
        return 0;
    }

    const ASensor* hallSensor = WaitForHallSensor(manager);
    if (hallSensor == nullptr) {
        return 0;
    }

    UinputLid uinput;
    if (!uinput.Init()) {
        return 1;
    }

    ALooper* looper = ALooper_prepare(ALOOPER_PREPARE_ALLOW_NON_CALLBACKS);
    if (looper == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "ALooper_prepare failed");
        return 1;
    }

    while (!gStop) {
        ASensorEventQueue* queue =
                ASensorManager_createEventQueue(manager, looper, kSensorIdent, nullptr, nullptr);
        if (queue == nullptr) {
            __android_log_print(ANDROID_LOG_WARN, LOG_TAG,
                                "createEventQueue failed; retrying");
            usleep(kSensorRetryDelayUs);
            continue;
        }

        if (ASensorEventQueue_registerSensor(queue, hallSensor, 0, 0) < 0) {
            __android_log_print(ANDROID_LOG_WARN, LOG_TAG,
                                "registerSensor failed; retrying");
            ASensorManager_destroyEventQueue(manager, queue);
            usleep(kSensorRetryDelayUs);
            continue;
        }

        __android_log_print(ANDROID_LOG_INFO, LOG_TAG,
                            "started threshold=%0.2f invert=%d sensor=%s wakeup=%d",
                            config.threshold, config.invert, ASensor_getName(hallSensor),
                            ASensor_isWakeUpSensor(hallSensor));

        bool haveState = false;
        bool lastClosed = false;
        bool recreateQueue = false;

        while (!gStop && !recreateQueue) {
            int pollResult = ALooper_pollOnce(kSensorPollTimeoutMs, nullptr, nullptr, nullptr);
            if (pollResult == ALOOPER_POLL_ERROR) {
                __android_log_print(ANDROID_LOG_WARN, LOG_TAG,
                                    "ALooper_pollOnce failed; recreating sensor queue");
                recreateQueue = true;
                break;
            }

            ASensorEvent events[16];
            ssize_t count = 0;
            while ((count = ASensorEventQueue_getEvents(queue, events, 16)) > 0) {
                for (ssize_t i = 0; i < count; ++i) {
                    float value = events[i].data[0];
                    bool closed = value <= config.threshold;
                    if (config.invert) {
                        closed = !closed;
                    }

                    if (!haveState || closed != lastClosed) {
                        if (!uinput.Send(closed)) {
                            ASensorEventQueue_disableSensor(queue, hallSensor);
                            ASensorManager_destroyEventQueue(manager, queue);
                            return 1;
                        }
                        __android_log_print(ANDROID_LOG_INFO, LOG_TAG,
                                            "hall=%0.3f -> SW_LID=%d", value,
                                            closed ? 1 : 0);
                        haveState = true;
                        lastClosed = closed;
                    } else {
                        __android_log_print(ANDROID_LOG_DEBUG, LOG_TAG,
                                            "hall=%0.3f unchanged SW_LID=%d", value,
                                            closed ? 1 : 0);
                    }
                }
            }

            if (count < 0) {
                __android_log_print(ANDROID_LOG_WARN, LOG_TAG,
                                    "sensor event read failed: %zd; recreating sensor queue",
                                    count);
                recreateQueue = true;
            }
        }

        ASensorEventQueue_disableSensor(queue, hallSensor);
        ASensorManager_destroyEventQueue(manager, queue);
        if (!gStop) {
            usleep(kSensorRetryDelayUs);
        }
    }
    return 0;
}

}  // namespace

int main(int argc, char** argv) {
    signal(SIGTERM, SignalHandler);
    signal(SIGINT, SignalHandler);

    Config config = ParseConfig(argc, argv);
    int rc = RunBridge(config);
    return gStop ? 0 : rc;
}
