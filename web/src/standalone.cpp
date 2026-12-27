// libc++ diagnostic paths can pull in WASI calls even for a pure byte
// parser. These linker wrappers deny those capabilities without host imports.
#include <wasi/api.h>

extern "C" {
__wasi_errno_t __wrap___wasi_fd_close(__wasi_fd_t) {
    return __WASI_ERRNO_BADF;
}
__wasi_errno_t __wrap___wasi_fd_write(__wasi_fd_t, const __wasi_ciovec_t*, size_t,
                                     __wasi_size_t*) {
    return __WASI_ERRNO_BADF;
}
__wasi_errno_t __wrap___wasi_fd_seek(__wasi_fd_t, __wasi_filedelta_t,
                                    __wasi_whence_t, __wasi_filesize_t*) {
    return __WASI_ERRNO_BADF;
}
__wasi_errno_t __wrap___wasi_random_get(uint8_t*, __wasi_size_t) {
    return __WASI_ERRNO_NOSYS;
}
}
