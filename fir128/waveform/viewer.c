#define _POSIX_C_SOURCE 200809L
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <inttypes.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "../reference.h"

enum { RATE = 48000, VIEW = 1920, FPS = 30, BLOCK = 256 };

struct display {
    Display *connection;
    Window root, window;
    Pixmap page;
    GC pen;
    XFontStruct *large, *normal;
    unsigned long ink, muted, background, panel, grid, input, output;
    int width, height;
};

struct controls {
    int paused, bypass, quit;
    size_t position;
};

static void board_keys(int fd, struct controls *state)
{
    struct input_event event;
    while (fd >= 0 && read(fd, &event, sizeof(event)) == sizeof(event)) {
        if (event.type != EV_KEY || event.value == 2)
            continue;
        switch (event.code) {
        case KEY_F5: // HPS user button
            if (event.value) {
                state->position = 0;
                puts("HPS KEY0: restart");
            }
            break;
        case KEY_F6: // SW0
            state->paused = !state->paused;
            printf("SW0: %s\n", state->paused ? "pause" : "resume");
            break;
        case KEY_F7: // SW1
            state->bypass = !!event.value;
            printf("SW1: %s\n", state->bypass ? "bypass" : "filter");
            break;
        case KEY_F8: // SW2
            state->position = 0;
            puts("SW2: restart");
            break;
        case KEY_F9: // SW3
            state->quit = 1;
            puts("SW3: exit");
            break;
        }
    }
    fflush(stdout);
}

static int switch_bypass(int fd)
{
    enum { BITS = sizeof(unsigned long) * 8 };
    unsigned long keys[(KEY_MAX / BITS) + 1] = {0};
    if (fd < 0 || ioctl(fd, EVIOCGKEY(sizeof(keys)), keys) < 0)
        return 0;
    return (keys[KEY_F7 / BITS] >> (KEY_F7 % BITS)) & 1;
}

static void require(int ok, const char *message)
{
    if (!ok) {
        fprintf(stderr, "%s\n", message);
        exit(EXIT_FAILURE);
    }
}

static uint64_t nanos(void)
{
    struct timespec time;
    require(clock_gettime(CLOCK_MONOTONIC, &time) == 0, "clock_gettime failed");
    return (uint64_t)time.tv_sec * 1000000000 + time.tv_nsec;
}

static int16_t *read_clip(const char *path, size_t *count)
{
    FILE *clip = fopen(path, "rb");
    require(clip && fseek(clip, 0, SEEK_END) == 0, "Could not open PCM clip");
    long length = ftell(clip);
    require(length >= 2 * VIEW && length % 2 == 0 && length <= 2 * RATE * 600,
            "Expected signed 16-bit PCM between 40 ms and 10 minutes");
    rewind(clip);
    *count = (size_t)length / 2;
    int16_t *input = malloc((size_t)length);
    require(input != NULL, "Could not allocate PCM buffer");
    require(fread(input, 2, *count, clip) == *count, "Could not read PCM clip");
    fclose(clip);
    return input;
}

static unsigned long color(Display *display, int screen, const char *name)
{
    XColor chosen, exact;
    require(XAllocNamedColor(display, DefaultColormap(display, screen),
                            name, &chosen, &exact), "Could not set display color");
    return chosen.pixel;
}

static XFontStruct *font(Display *display, const char *name)
{
    XFontStruct *chosen = XLoadQueryFont(display, name);
    if (!chosen)
        chosen = XLoadQueryFont(display, "fixed");
    require(chosen != NULL, "No X11 font is available");
    return chosen;
}

static struct display open_display(void)
{
    struct display view = {0};
    Display *d = view.connection = XOpenDisplay(NULL);
    require(d != NULL, "Could not open the X11 display. Set DISPLAY to the HDMI desktop.");
    int screen = DefaultScreen(d);
    view.root = RootWindow(d, screen);
    view.width = DisplayWidth(d, screen);
    view.height = DisplayHeight(d, screen);
    require(view.width >= 640 && view.height >= 480, "Display must be at least 640x480");
    view.background = color(d, screen, "#0a1422");
    view.panel = color(d, screen, "#122235");
    view.grid = color(d, screen, "#385068");
    view.ink = color(d, screen, "#f5f8fc");
    view.muted = color(d, screen, "#abbfd3");
    view.input = color(d, screen, "#84b8ff");
    view.output = color(d, screen, "#5fe4bf");
    XSetWindowAttributes attributes = {
        .override_redirect = True,
        .background_pixel = view.background,
        .event_mask = KeyPressMask | StructureNotifyMask
    };
    view.window = XCreateWindow(d, view.root, 0, 0, view.width, view.height, 0,
                               CopyFromParent, InputOutput, CopyFromParent,
                               CWOverrideRedirect | CWBackPixel | CWEventMask, &attributes);
    XStoreName(d, view.window, "DE10-Nano guitar FIR waveform");
    view.page = XCreatePixmap(d, view.window, view.width, view.height, DefaultDepth(d, screen));
    view.pen = XCreateGC(d, view.page, 0, NULL);
    view.large = font(d, "-*-helvetica-bold-r-normal--24-*-*-*-*-*-*-*");
    view.normal = font(d, "9x15");
    XMapRaised(d, view.window);
    XSync(d, False);
    XSetInputFocus(d, view.window, RevertToPointerRoot, CurrentTime);
    return view;
}

static void fill(const struct display *v, unsigned long pixel, int x, int y, int w, int h)
{
    XSetForeground(v->connection, v->pen, pixel);
    XFillRectangle(v->connection, v->page, v->pen, x, y, w, h);
}

static void label(const struct display *v, unsigned long pixel, XFontStruct *type,
                  int x, int y, const char *text)
{
    XSetForeground(v->connection, v->pen, pixel);
    XSetFont(v->connection, v->pen, type->fid);
    XDrawString(v->connection, v->page, v->pen, x, y, text, (int)strlen(text));
}

static void plot(const struct display *v, const int16_t *samples, int top, int height,
                 unsigned long pixel, const char *title, int guide_twice_sample)
{
    const int left = 74, right = v->width - 44;
    const int y0 = top + 41, y1 = top + height - 28, center = (y0 + y1) / 2;
    Display *d = v->connection;
    fill(v, v->panel, 28, top, v->width - 56, height);
    label(v, pixel, v->normal, 43, top + 23, title);
    XSetForeground(d, v->pen, v->grid);
    for (int i = 0; i <= 4; ++i) {
        int x = left + i * (right - left) / 4;
        XDrawLine(d, v->page, v->pen, x, y0, x, y1);
    }
    for (int i = 0; i <= 2; ++i) {
        int y = y0 + i * (y1 - y0) / 2;
        XDrawLine(d, v->page, v->pen, left, y, right, y);
    }
    label(v, v->muted, v->normal, 40, y0 + 5, "+1");
    label(v, v->muted, v->normal, 49, center + 5, "0");
    label(v, v->muted, v->normal, 40, y1 + 5, "-1");
    const char *ticks[] = {"0", "10", "20", "30", "40 ms"};
    for (int i = 0; i <= 4; ++i)
        label(v, v->muted, v->normal, left + i * (right - left) / 4 - (i == 4 ? 40 : 0),
              y1 + 20, ticks[i]);
    const int guide_x = left + guide_twice_sample * (right - left) / (2 * VIEW);
    XSetForeground(d, v->pen, v->muted);
    for (int y = y0; y < y1; y += 8)
        XDrawLine(d, v->page, v->pen, guide_x, y, guide_x, y + 3 < y1 ? y + 3 : y1);
    XSetForeground(d, v->pen, pixel);
    int previous = center;
    for (int x = left; x < right; ++x) {
        size_t begin = (size_t)(x - left) * VIEW / (right - left);
        size_t end = (size_t)(x - left + 1) * VIEW / (right - left);
        if (end <= begin)
            end = begin + 1;
        int low = samples[begin], high = low;
        for (size_t i = begin + 1; i < end; ++i) {
            if (samples[i] < low) low = samples[i];
            if (samples[i] > high) high = samples[i];
        }
        int top_y = center - high * (y1 - y0) / 65536;
        int bottom_y = center - low * (y1 - y0) / 65536;
        int middle = (top_y + bottom_y) / 2;
        XDrawLine(d, v->page, v->pen, x, top_y, x, bottom_y);
        if (x > left)
            XDrawLine(d, v->page, v->pen, x - 1, previous, x, middle);
        previous = middle;
    }
}

static void draw(const struct display *v, const int16_t *input, const int16_t *filtered,
                 size_t position, size_t count, double compute_ms, int paused, int bypass,
                 int verified_fpga)
{
    char text[96];
    const int height = (v->height - 190) / 2;
    const int reference_twice_sample = 2 * (VIEW / 4);
    const int delay_twice_sample = bypass ? 0 : FIR_TAPS - 1;
    const double delay_samples = delay_twice_sample / 2.0;
    fill(v, v->background, 0, 0, v->width, v->height);
    label(v, v->ink, v->large, 28, 45, "DE10-Nano Guitar FIR");
    snprintf(text, sizeof(text), "48 kHz  |  %d taps  |  %.3f / %.2f s  |  %s REPLAY",
             FIR_TAPS, position / (double)RATE, count / (double)RATE,
             paused ? "PAUSED" : "PLAYING");
    label(v, v->muted, v->normal, 28, 73, text);
    fill(v, v->grid, 28, 88, v->width - 56, 1);
    snprintf(text, sizeof(text), "FIR GROUP DELAY  %.3f ms / %.1f samples%s",
             delay_samples * 1000.0 / RATE, delay_samples, bypass ? " (bypass)" : "");
    label(v, v->output, v->normal, 28, 114, text);
    if (verified_fpga)
        snprintf(text, sizeof(text), "Saved FPGA output matches ARM  |  Dashed delay guides");
    else
        snprintf(text, sizeof(text), "ARM COMPUTE  %.3f ms / 256 samples (mean)", compute_ms);
    label(v, v->muted, v->normal, 28, 138, text);
    plot(v, input + position, 154, height, v->input, "BEFORE / ORIGINAL", reference_twice_sample);
    plot(v, (bypass ? input : filtered) + position, 164 + height, height, v->output,
         bypass ? "AFTER / BYPASS" : verified_fpga ? "AFTER / FPGA 6 kHz LOW-PASS"
                                                : "AFTER / 6 kHz LOW-PASS",
         reference_twice_sample + delay_twice_sample);
    label(v, v->muted, v->normal, 28, v->height - 12, "SW0 Pause / resume   SW1 Bypass   HPS KEY0 / SW2 Restart   SW3 Exit");
    XCopyArea(v->connection, v->page, v->window, v->pen, 0, 0, v->width, v->height, 0, 0);
    XFlush(v->connection);
}

static unsigned char component(unsigned long pixel, unsigned long mask)
{
    if (!mask)
        return 0;
    unsigned shift = 0;
    while (((mask >> shift) & 1) == 0)
        ++shift;
    return (unsigned char)(((pixel & mask) >> shift) * 255 / (mask >> shift));
}

static void capture(const struct display *v, const char *path)
{
    XSync(v->connection, False);
    XImage *image = XGetImage(v->connection, v->root, 0, 0, v->width, v->height,
                              AllPlanes, ZPixmap);
    require(image != NULL, "Could not read the displayed desktop");
    FILE *file = fopen(path, "wb");
    require(file != NULL, "Could not open capture output");
    fprintf(file, "P6\n%d %d\n255\n", v->width, v->height);
    for (int y = 0; y < v->height; ++y)
        for (int x = 0; x < v->width; ++x) {
            unsigned long pixel = XGetPixel(image, x, y);
            fputc(component(pixel, image->red_mask), file);
            fputc(component(pixel, image->green_mask), file);
            fputc(component(pixel, image->blue_mask), file);
        }
    int failed = ferror(file);
    require(fclose(file) == 0 && !failed, "Could not write capture");
    XDestroyImage(image);
}

int main(int argc, char **argv)
{
    const char *fpga_path = NULL;
    if (argc >= 3 && strcmp(argv[1], "--fpga-output") == 0) {
        fpga_path = argv[2];
        argc -= 2;
        argv += 2;
    }
    require(argc == 2 || argc == 4,
            "Usage: viewer [--fpga-output filtered.s16le] input.s16le [capture.ppm seconds]");
    size_t count;
    int16_t *input = read_clip(argv[1], &count);
    int16_t *filtered = malloc(count * sizeof(*filtered));
    require(filtered != NULL, "Could not allocate output buffer");
    uint64_t start = nanos();
    fir_reference(input, filtered, BLOCK);
    for (size_t i = BLOCK; i < count; i += BLOCK)
        fir_range(input, filtered, i, count - i < BLOCK ? count : i + BLOCK);
    double mean_ms = (nanos() - start) / 1000000.0 / ((count + BLOCK - 1) / BLOCK);
    if (fpga_path) {
        size_t fpga_count;
        int16_t *fpga = read_clip(fpga_path, &fpga_count);
        require(fpga_count == count, "FPGA and input PCM files differ in length");
        require(memcmp(fpga, filtered, count * sizeof(*fpga)) == 0,
                "Saved FPGA samples do not match the ARM FIR reference");
        free(filtered);
        filtered = fpga;
        printf("Verified %zu saved FPGA samples against the ARM FIR reference.\n", count);
    }

    size_t position = 0;
    if (argc == 4) {
        char *end;
        errno = 0;
        double seconds = strtod(argv[3], &end);
        require(end != argv[3] && !*end && !errno && isfinite(seconds) && seconds >= 0 &&
                seconds <= (count - VIEW) / (double)RATE, "Capture time outside clip");
        position = (size_t)(seconds * RATE);
    }
    struct display view = open_display();
    if (argc == 4) {
        draw(&view, input, filtered, position, count, mean_ms, 1, 0, fpga_path != NULL);
        capture(&view, argv[2]);
    } else {
        int button = open("/dev/input/by-path/platform-keys-event", O_RDONLY | O_NONBLOCK);
        int switches = open("/dev/input/by-path/platform-soc:base-fpga-region:keys-event",
                            O_RDONLY | O_NONBLOCK);
        printf("Board input: HPS button %s; FPGA switches %s\n",
               button >= 0 ? "ready" : "unavailable", switches >= 0 ? "ready" : "unavailable");
        struct controls state = {.bypass = switch_bypass(switches)};
        uint64_t last = nanos();
        while (!state.quit) {
            board_keys(button, &state);
            board_keys(switches, &state);
            while (XPending(view.connection)) {
                XEvent event;
                XNextEvent(view.connection, &event);
                if (event.type == KeyPress) {
                    KeySym key = XLookupKeysym(&event.xkey, 0);
                    if (key == XK_q || key == XK_Escape) state.quit = 1;
                    if (key == XK_space) state.paused = !state.paused;
                    if (key == XK_r) state.position = 0;
                }
            }
            if (state.quit)
                break;
            uint64_t now = nanos();
            if (!state.paused) {
                state.position += (size_t)((now - last) * RATE / 1000000000);
                if (state.position > count - VIEW)
                    state.position = 0;
            }
            last = now;
            draw(&view, input, filtered, state.position, count, mean_ms, state.paused, state.bypass,
                 fpga_path != NULL);
            const struct timespec frame = {0, 1000000000 / FPS};
            nanosleep(&frame, NULL);
        }
        if (button >= 0) close(button);
        if (switches >= 0) close(switches);
    }
    XCloseDisplay(view.connection);
    free(filtered);
    free(input);
    printf("Displayed %zu samples, ARM mean %.3f ms per block\n", count, mean_ms);
    return 0;
}
