/*
 * Copyright (C) 2026 The LineageOS Project
 * SPDX-License-Identifier: Apache-2.0
 */

#define _POSIX_C_SOURCE 200809L

#include <signal.h>
#include <stddef.h>

__attribute__((constructor)) static void IgnoreSigpipe(void) {
    struct sigaction action = {
            .sa_handler = SIG_IGN,
    };

    sigemptyset(&action.sa_mask);
    sigaction(SIGPIPE, &action, NULL);
}
