#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <cstdio>
#include <cstring>
#include <string>

int main(int argc, char** argv) {
    std::string cmd = "status";
    if (argc > 1) {
        cmd.clear();
        for (int i = 1; i < argc; ++i) {
            if (i > 1) cmd.push_back(' ');
            cmd += argv[i];
        }
    }
    cmd.push_back('\n');

    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) {
        std::perror("socket");
        return 1;
    }
    struct sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::snprintf(addr.sun_path, sizeof(addr.sun_path), "/run/harmonia-audio.sock");
    if (connect(fd, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) != 0) {
        std::perror("connect(/run/harmonia-audio.sock)");
        close(fd);
        return 1;
    }
    (void)write(fd, cmd.data(), cmd.size());
    shutdown(fd, SHUT_WR);

    char buf[4096];
    ssize_t n;
    while ((n = read(fd, buf, sizeof(buf))) > 0) {
        (void)fwrite(buf, 1, static_cast<size_t>(n), stdout);
    }
    close(fd);
    return 0;
}
