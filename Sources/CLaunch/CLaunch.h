//
//  Passgate
//
//  Created by Marc Märdian on 29.12.26.
//  Copyright © 2026 Marc Märdian Software Development. Licensed under the MIT License.
//

#ifndef PASSGATE_CLAUNCH_H
#define PASSGATE_CLAUNCH_H

#include <launch.h>
#include <stddef.h>

/// `launch_activate_socket` with nullable pointers. Swift imports the original with non-null
/// out pointers, which cannot be passed an empty pointer to fill.
/// Returns 0 on success, ESRCH when the process was not started by launchd, ENOENT when the
/// plist has no socket with this name.
static inline int passgate_activate_socket(const char *name, int **fds, size_t *count) {
    return launch_activate_socket(name, fds, count);
}

#endif
