// SPDX-License-Identifier: MIT
// s24-bench: plays OneiOS's bench/*.seq touch sequences (home.seq: the swipe benchmark, appspam.seq: the app
// open/close benchmark) on the phone itself, during an iKernel session, by writing evdev events into Samsung's
// sec_touchscreen. iKernel's touch reader (ikernel_host/touch.rs) never grabs the device, so the events written here
// reach it as the panel's own do. No PC and no adb: it runs as root from Termux.
//
//   s24-bench [-n PASSES] [-i IDLE_S] [-o LOG] [-d] FILE.seq [FILE.seq ...]
//
// It waits for the trigger: volume up pressed three times within 3 s (iOS only shows its volume bar). Then IDLE_S
// seconds untouched (an idle baseline window), then each file PASSES times, IDLE_S seconds between files. Every phase
// is logged with the CLOCK_MONOTONIC time xnuhost's log uses ("[ 37643.455]"), so its scanout and thermal lines can
// be cut into the same windows afterwards.
//
// .seq: "# comment", commands split by ';' or new lines:
//   tap X Y                   a finger down at X, Y (percent of the screen), up 60 ms later
//   swipe X0 Y0 X1 Y1 MS N    a finger moved from one point to the other in MS ms, in N steps
//   wait MS
//   repeat N ... end          the lines between, N times
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static FILE *logf;
static int touch_fd = -1;
static int min_x, max_x, min_y, max_y;
static int tracking = 100;
static int dry;      // -d: no device, no trigger, no idle: count the events and time each file
static long events;

static double mono(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

static void say(const char *fmt, ...) {
    char text[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(text, sizeof text, fmt, ap);
    va_end(ap);
    double m = mono();
    fprintf(logf, "[%6ld.%03ld] s24-bench %s\n", (long)m, (long)((m - (long)m) * 1000), text);
    fflush(logf);
}

static void sleep_ms(double ms) {
    if (ms <= 0) return;
    struct timespec t = {(time_t)(ms / 1000), (long)((ms - (long)(ms / 1000) * 1000) * 1e6)};
    while (nanosleep(&t, &t) < 0 && errno == EINTR) {
    }
}

static void emit(int type, int code, int value) {
    events++;
    if (dry) return;
    struct input_event e;
    memset(&e, 0, sizeof e);
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    e.input_event_sec = t.tv_sec;
    e.input_event_usec = t.tv_nsec / 1000;
    e.type = type;
    e.code = code;
    e.value = value;
    if (write(touch_fd, &e, sizeof e) != (ssize_t)sizeof e) say("write: %s", strerror(errno));
}

static int ax(double pct) { return min_x + (int)((max_x - min_x) * pct / 100.0 + 0.5); }
static int ay(double pct) { return min_y + (int)((max_y - min_y) * pct / 100.0 + 0.5); }

static void down(double x, double y) {
    emit(EV_ABS, ABS_MT_SLOT, 0);
    emit(EV_ABS, ABS_MT_TRACKING_ID, tracking++);
    emit(EV_ABS, ABS_MT_POSITION_X, ax(x));
    emit(EV_ABS, ABS_MT_POSITION_Y, ay(y));
    emit(EV_ABS, ABS_MT_TOUCH_MAJOR, 8);
    emit(EV_KEY, BTN_TOUCH, 1);
    emit(EV_SYN, SYN_REPORT, 0);
}

static void move(double x, double y) {
    emit(EV_ABS, ABS_MT_POSITION_X, ax(x));
    emit(EV_ABS, ABS_MT_POSITION_Y, ay(y));
    emit(EV_SYN, SYN_REPORT, 0);
}

static void up(void) {
    emit(EV_ABS, ABS_MT_TRACKING_ID, -1);
    emit(EV_KEY, BTN_TOUCH, 0);
    emit(EV_SYN, SYN_REPORT, 0);
}

static void swipe(double x0, double y0, double x1, double y1, double ms, int steps) {
    if (steps < 1) steps = 1;
    double start = mono();
    down(x0, y0);
    for (int i = 1; i <= steps; i++) {
        double due = start + ms / 1000.0 * i / steps;
        sleep_ms((due - mono()) * 1000);
        move(x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps);
    }
    up();
}

// The file's commands, one per entry, with "repeat N"/"end" kept as commands.
static char *cmds[4096];
static int ncmds;

static int load(const char *path) {
    FILE *f = fopen(path, "r");
    if (!f) return -1;
    ncmds = 0;
    char line[1024];
    while (fgets(line, sizeof line, f)) {
        char *hash = strchr(line, '#');
        if (hash) *hash = 0;
        for (char *save = NULL, *c = strtok_r(line, ";\n\r", &save); c; c = strtok_r(NULL, ";\n\r", &save)) {
            while (*c == ' ' || *c == '\t') c++;
            if (*c && ncmds < 4096) cmds[ncmds++] = strdup(c);
        }
    }
    fclose(f);
    return 0;
}

static int run(int from, int to);

// Runs one command at index i; returns the index of the next one.
static int step(int i, int to) {
    char word[16];
    double a[6] = {0};
    int n = sscanf(cmds[i], "%15s %lf %lf %lf %lf %lf %lf", word, &a[0], &a[1], &a[2], &a[3], &a[4], &a[5]) - 1;
    if (!strcmp(word, "tap") && n >= 2) {
        down(a[0], a[1]);
        sleep_ms(60);
        up();
    } else if (!strcmp(word, "swipe") && n >= 4) {
        swipe(a[0], a[1], a[2], a[3], n >= 5 ? a[4] : 300, n >= 6 ? (int)a[5] : 16);
    } else if (!strcmp(word, "wait") && n >= 1) {
        sleep_ms(a[0]);
    } else if (!strcmp(word, "repeat")) {
        int depth = 0, end = -1;
        for (int j = i + 1; j < to; j++) {
            if (!strncmp(cmds[j], "repeat", 6)) depth++;
            else if (!strcmp(cmds[j], "end") && depth-- == 0) { end = j; break; }
        }
        if (end < 0) end = to;
        int times = n >= 1 ? (int)a[0] : 1;
        for (int k = 0; k < times; k++) run(i + 1, end);
        return end + 1;
    } else if (strcmp(word, "end")) {
        say("skipped: %s", cmds[i]);
    }
    return i + 1;
}

static int run(int from, int to) {
    for (int i = from; i < to;) i = step(i, to);
    return 0;
}

static int has_bit(const unsigned long *bits, int bit) {
    return (bits[bit / (8 * sizeof(long))] >> (bit % (8 * sizeof(long)))) & 1;
}

// The first /dev/input/event* whose name is the given one (or, for keys, that has KEY_VOLUMEUP).
static int open_input(const char *name, int key, int flags) {
    for (int i = 0; i < 64; i++) {
        char path[64], got[128] = "";
        snprintf(path, sizeof path, "/dev/input/event%d", i);
        int fd = open(path, flags);
        if (fd < 0) continue;
        ioctl(fd, EVIOCGNAME(sizeof got - 1), got);
        unsigned long keys[KEY_CNT / (8 * sizeof(long)) + 1];
        memset(keys, 0, sizeof keys);
        ioctl(fd, EVIOCGBIT(EV_KEY, sizeof keys), keys);
        if ((name && !strcmp(got, name)) || (key && has_bit(keys, key))) {
            say("%s: \"%s\"", path, got);
            return fd;
        }
        close(fd);
    }
    return -1;
}

// Every device with a volume up key is read at once: on the S24 the first one in /dev/input can be another
// device that declares the key (the headset jack's, say), never pressed.
static void wait_trigger(void) {
    struct pollfd fds[64];
    int n = 0;
    for (int i = 0; i < 64 && n < 64; i++) {
        char path[64], got[128] = "";
        snprintf(path, sizeof path, "/dev/input/event%d", i);
        int fd = open(path, O_RDONLY | O_NONBLOCK);
        if (fd < 0) continue;
        unsigned long keys[KEY_CNT / (8 * sizeof(long)) + 1];
        memset(keys, 0, sizeof keys);
        ioctl(fd, EVIOCGBIT(EV_KEY, sizeof keys), keys);
        if (!has_bit(keys, KEY_VOLUMEUP)) {
            close(fd);
            continue;
        }
        ioctl(fd, EVIOCGNAME(sizeof got - 1), got);
        say("volume up on %s: \"%s\"", path, got);
        fds[n].fd = fd;
        fds[n].events = POLLIN;
        n++;
    }
    if (n == 0) {
        say("no volume key device: starting in 60 s");
        sleep_ms(60000);
        return;
    }
    say("waiting: volume up three times within 3 s");
    double presses[3] = {0};
    for (;;) {
        if (poll(fds, n, -1) < 0) {
            if (errno == EINTR) continue;
            say("poll: %s", strerror(errno));
            break;
        }
        int fired = 0;
        for (int i = 0; i < n; i++) {
            if (!(fds[i].revents & POLLIN)) continue;
            struct input_event e;
            while (read(fds[i].fd, &e, sizeof e) == (ssize_t)sizeof e) {
                if (e.type != EV_KEY || e.code != KEY_VOLUMEUP || e.value != 1) continue;
                presses[0] = presses[1];
                presses[1] = presses[2];
                presses[2] = mono();
                say("volume up (%d)", i);
                if (presses[0] > 0 && presses[2] - presses[0] < 3.0) fired = 1;
            }
        }
        if (fired) break;
    }
    for (int i = 0; i < n; i++) close(fds[i].fd);
    say("trigger");
}

int main(int argc, char **argv) {
    int passes = 5, idle = 20, opt;
    const char *out = "/data/local/tmp/oneios/logs/s24-bench.log";
    while ((opt = getopt(argc, argv, "n:i:o:d")) != -1) {
        if (opt == 'd') dry = 1, idle = 0, out = "/dev/stderr";
        else if (opt == 'n') passes = atoi(optarg);
        else if (opt == 'i') idle = atoi(optarg);
        else if (opt == 'o') out = optarg;
        else return 2;
    }
    if (optind >= argc) {
        fprintf(stderr, "usage: s24-bench [-n PASSES] [-i IDLE_S] [-o LOG] FILE.seq...\n");
        return 2;
    }
    logf = fopen(out, "a");
    if (!logf) logf = stderr;
    if (dry) max_x = 1079, max_y = 2339;
    else touch_fd = open_input("sec_touchscreen", 0, O_RDWR);
    if (!dry && touch_fd < 0) {
        say("no sec_touchscreen");
        return 1;
    }
    struct input_absinfo abs;
    if (!dry) {
        if (ioctl(touch_fd, EVIOCGABS(ABS_MT_POSITION_X), &abs) < 0) return 1;
        min_x = abs.minimum, max_x = abs.maximum;
        if (ioctl(touch_fd, EVIOCGABS(ABS_MT_POSITION_Y), &abs) < 0) return 1;
        min_y = abs.minimum, max_y = abs.maximum;
    }
    say("touch X %d..%d Y %d..%d; %d passes, %d s idle", min_x, max_x, min_y, max_y, passes, idle);
    if (!dry) wait_trigger();
    say("phase idle start");
    sleep_ms(idle * 1000.0);
    say("phase idle end");
    for (int f = optind; f < argc; f++) {
        if (load(argv[f]) < 0) {
            say("cannot read %s", argv[f]);
            continue;
        }
        const char *base = strrchr(argv[f], '/') ? strrchr(argv[f], '/') + 1 : argv[f];
        say("phase %s start", base);
        for (int p = 0; p < passes; p++) {
            run(0, ncmds);
            say("phase %s pass %d done", base, p + 1);
        }
        say("phase %s end (%ld events so far)", base, events);
        sleep_ms(idle * 1000.0);
    }
    say("done");
    return 0;
}
