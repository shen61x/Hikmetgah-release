#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static int await_exit(pid_t child, int *status, int options) {
    pid_t result;
    do { result = waitpid(child, status, options); } while (result < 0 && errno == EINTR);
    return result;
}

static int owner_gone(int timeout) {
    struct pollfd owner = { STDIN_FILENO, POLLIN, 0 };
    int result;
    do { result = poll(&owner, 1, timeout); } while (result < 0 && errno == EINTR);
    if (result <= 0) return result < 0;
    char byte;
    return read(STDIN_FILENO, &byte, 1) <= 0;
}

static pid_t spawn(char **args) {
    pid_t child = fork();
    if (child != 0) return child;
    int null = open("/dev/null", O_RDONLY);
    if (null < 0 || dup2(null, STDIN_FILENO) < 0) _exit(126);
    if (null > STDIN_FILENO) close(null);
    sigset_t empty;
    sigemptyset(&empty);
    sigprocmask(SIG_SETMASK, &empty, NULL);
    signal(SIGTERM, SIG_DFL);
    signal(SIGINT, SIG_DFL);
    signal(SIGPIPE, SIG_DFL);
    execv(args[0], args);
    _exit(127);
}

int main(int argc, char **argv) {
    if (argc < 2) return 64;
    (void)setsid();
    if (strcmp(argv[1], "--run") != 0 || argc < 3 || argv[2][0] != '/') return 64;
    if (owner_gone(0)) return 0;
    pid_t child = spawn(argv + 2);
    if (child <= 0) return 71;
    int status;
    for (;;) {
        int result = await_exit(child, &status, WNOHANG);
        if (result < 0) return 71;
        if (result > 0) return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
        if (!owner_gone(150)) continue;
        kill(child, SIGTERM);
        for (int i = 0; i < 15; ++i) {
            result = await_exit(child, &status, WNOHANG);
            if (result != 0) return result < 0 ? 71 : 0;
            struct timespec delay = {0, 100000000};
            nanosleep(&delay, NULL);
        }
        kill(child, SIGKILL);
        return await_exit(child, &status, 0) < 0 ? 71 : 0;
    }
}
