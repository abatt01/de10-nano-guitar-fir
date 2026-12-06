#define _FILE_OFFSET_BITS 64
#define _POSIX_C_SOURCE 200809L
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

enum {
    WIDTH = 512, HEIGHT = 384, RATE = 48000, WINDOW = 1920, RING = 8192,
    RING_WORD = 0x2000, BANK0_WORD = 0x8000, BANK1_WORD = 0x18000,
    REG_ID = 0, REG_HEAD = 1, REG_STATUS = 2, REG_DISPLAY = 3,
    DISPLAY_PHYS = 0xff300000u, DISPLAY_SIZE = 0x100000,
    INK = 0xff, MUTED = 0x96, GRID = 0x49, PANEL = 0x05, INPUT = 0x9f, FILTERED = 0x7d
};

static uint8_t page[HEIGHT][WIDTH];

static const uint8_t letters[][7] = {
    {14,17,17,31,17,17,17}, {30,17,17,30,17,17,30}, {14,17,16,16,16,17,14},
    {30,17,17,17,17,17,30}, {31,16,16,30,16,16,31}, {31,16,16,30,16,16,16},
    {14,17,16,23,17,17,15}, {17,17,17,31,17,17,17}, {14,4,4,4,4,4,14},
    {7,2,2,2,18,18,12}, {17,18,20,24,20,18,17}, {16,16,16,16,16,16,31},
    {17,27,21,21,17,17,17}, {17,25,21,19,17,17,17}, {14,17,17,17,17,17,14},
    {30,17,17,30,16,16,16}, {14,17,17,17,21,18,13}, {30,17,17,30,20,18,17},
    {15,16,16,14,1,1,30}, {31,4,4,4,4,4,4}, {17,17,17,17,17,17,14},
    {17,17,17,17,17,10,4}, {17,17,17,21,21,21,10}, {17,17,10,4,10,17,17},
    {17,17,10,4,4,4,4}, {31,1,2,4,8,16,31},
};
static const uint8_t digits[][7] = {
    {14,17,19,21,25,17,14}, {4,12,4,4,4,4,14}, {14,17,1,6,8,16,31},
    {30,1,1,14,1,1,30}, {2,6,10,18,31,2,2}, {31,16,16,30,1,1,30},
    {14,16,16,30,17,17,14}, {31,1,2,4,8,8,8}, {14,17,17,14,17,17,14},
    {14,17,17,15,1,1,14},
};

static void sleep_ms(long milliseconds)
{
    struct timespec period = {milliseconds / 1000, (milliseconds % 1000) * 1000000};
    nanosleep(&period, NULL);
}

static void rect(int x, int y, int w, int h, uint8_t color)
{
    for (int row = y; row < y + h; ++row)
        memset(page[row] + x, color, (size_t)w);
}

static void text(int x, int y, int scale, uint8_t color, const char *message)
{
    static const uint8_t blank[7], dot[7] = {0,0,0,0,0,0,4};
    static const uint8_t slash[7] = {1,2,2,4,8,8,16};
    static const uint8_t dash[7] = {0,0,0,31,0,0,0};
    for (; *message && x + 5 * scale < WIDTH; ++message, x += 6 * scale) {
        unsigned char ch = (unsigned char)*message;
        const uint8_t *glyph = blank;
        if (ch >= 'A' && ch <= 'Z') glyph = letters[ch - 'A'];
        if (ch >= '0' && ch <= '9') glyph = digits[ch - '0'];
        if (ch == '.') glyph = dot;
        if (ch == '/') glyph = slash;
        if (ch == '-') glyph = dash;
        for (int row = 0; row < 7; ++row)
            for (int col = 0; col < 5; ++col)
                if (glyph[row] & (16 >> col))
                    rect(x + col * scale, y + row * scale, scale, scale, color);
    }
}

static void plot(const int16_t *samples, int top, int peak, uint8_t color, const char *title)
{
    enum { LEFT = 34, RIGHT = 478, PLOT_HEIGHT = 92 };
    const int bottom = top + PLOT_HEIGHT;
    const int center = (top + bottom) / 2;
    rect(16, top - 18, 480, PLOT_HEIGHT + 33, PANEL);
    text(25, top - 14, 1, color, title);
    for (int tick = 0; tick <= 4; tick++) {
        const int x = LEFT + tick * (RIGHT - LEFT) / 4;
        rect(x, top, 1, PLOT_HEIGHT + 1, GRID);
        const char *labels[] = {"0", "10", "20", "30", "40 MS"};
        text(x - (tick == 4 ? 28 : 0), bottom + 5, 1, MUTED, labels[tick]);
    }
    rect(LEFT, center, RIGHT - LEFT, 1, GRID);
    int previous = center;
    for (int x = LEFT; x < RIGHT; ++x) {
        int begin = (x - LEFT) * WINDOW / (RIGHT - LEFT);
        int end = (x - LEFT + 1) * WINDOW / (RIGHT - LEFT);
        int low = samples[begin], high = low;
        for (int n = begin + 1; n < end; ++n) {
            if (samples[n] < low) low = samples[n];
            if (samples[n] > high) high = samples[n];
        }
        int y0 = center - high * (PLOT_HEIGHT / 2) / peak;
        int y1 = center - low * (PLOT_HEIGHT / 2) / peak;
        int middle = (y0 + y1) / 2;
        if (x != LEFT && previous < y0) y0 = previous;
        if (x != LEFT && previous > y1) y1 = previous;
        rect(x, y0, 1, y1 - y0 + 1, color);
        previous = middle;
    }
}

static uint32_t head(volatile uint32_t *device)
{
    uint32_t count = device[REG_HEAD];
    for (unsigned shift = 1; shift < 32; shift *= 2)
        count ^= count >> shift;
    return count;
}

static int read_samples(volatile uint32_t *device, int16_t *dry, int16_t *wet)
{
    const uint32_t end = head(device);
    if (end < WINDOW + 2)
        return 0;
    for (unsigned i = 0; i < WINDOW; ++i) {
        const uint32_t pair = device[RING_WORD + ((end - (WINDOW + 2) + i) & (RING - 1))];
        dry[i] = (int16_t)(pair & 0xffffu);
        wet[i] = (int16_t)(pair >> 16);
    }
    return head(device) - end < RING - WINDOW - 2;
}

static int show_frame(volatile uint32_t *device)
{
    unsigned bank = (device[REG_STATUS] & 1u) ^ 1u;
    volatile uint32_t *frame = device + (bank ? BANK1_WORD : BANK0_WORD);
    const uint8_t *pixels = (const uint8_t *)&page;
    for (size_t i = 0; i < WIDTH * HEIGHT / 4; ++i) {
        uint32_t four;
        memcpy(&four, pixels + i * 4, sizeof(four));
        frame[i] = four;
    }
    __sync_synchronize();
    device[REG_DISPLAY] = bank;
    for (int i = 0; i < 100; ++i) {
        if ((device[REG_STATUS] & 3u) == (2u | bank))
            return 1;
        sleep_ms(1);
    }
    return 0;
}

static int ppm(const char *path)
{
    FILE *file = fopen(path, "wb");
    if (!file) return 0;
    fprintf(file, "P6\n%d %d\n255\n", WIDTH * 2, HEIGHT * 2);
    uint8_t row[WIDTH * 6];
    for (int y = 0; y < HEIGHT; ++y) {
        for (int x = 0; x < WIDTH; ++x) {
            const uint8_t p = page[y][x], r = p >> 5, g = (p >> 2) & 7, b = p & 3;
            for (int repeat = 0; repeat < 2; ++repeat) {
                unsigned at = (unsigned)(6 * x + 3 * repeat);
                row[at] = (r << 5) | (r << 2) | (r >> 1);
                row[at + 1] = (g << 5) | (g << 2) | (g >> 1);
                row[at + 2] = b * 85;
            }
        }
        for (int repeat = 0; repeat < 2; ++repeat)
            if (fwrite(row, 1, sizeof(row), file) != sizeof(row)) {
                fclose(file);
                return 0;
            }
    }
    return fclose(file) == 0;
}

static int peak(const int16_t *samples)
{
    int result = 0;
    for (int n = 0; n < WINDOW; ++n) {
        int sample = abs((int)samples[n]);
        if (sample > result) result = sample;
    }
    return result;
}

int main(int argc, char **argv)
{
    if (argc != 1 && argc != 3) {
        fprintf(stderr, "Usage: viewer [first-live.ppm second-live.ppm]\n");
        return 1;
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    int fd = open("/dev/mem", O_RDWR | O_SYNC);
    if (fd < 0) { perror("open /dev/mem"); return 1; }
    volatile uint32_t *device = mmap(NULL, DISPLAY_SIZE, PROT_READ | PROT_WRITE,
                                     MAP_SHARED, fd, DISPLAY_PHYS);
    close(fd);
    if (device == MAP_FAILED) { perror("mmap live display"); return 1; }
    if (device[REG_ID] != 0x47545234u) {
        fprintf(stderr, "The live guitar effects FPGA image is required.\n");
        return 1;
    }
    int16_t dry[WINDOW], wet[WINDOW];
    unsigned screenshot = 1, displayed = 0;
    uint32_t last_capture = 0;
    int max_input = 0, max_output = 0;
    for (;;) {
        if (!read_samples(device, dry, wet)) { sleep_ms(10); continue; }
        const int input_peak = peak(dry), output_peak = peak(wet);
        const int largest_peak = input_peak > output_peak ? input_peak : output_peak;
        const int scale = largest_peak < 2048 ? 2048 : largest_peak;
        const unsigned switches = device[REG_STATUS] >> 2;
        char detail[64];
        rect(0, 0, WIDTH, HEIGHT, 0);
        text(16, 14, 2, INK, "LIVE GUITAR EFFECTS");
        static const char *const names[] = {"SW0 FIR", "SW1 DIST", "SW2 REVERB", "SW3 ECHO"};
        for (unsigned n = 0; n < 4; ++n) {
            const int enabled = (switches >> n) & 1u;
            const int x = 16 + (int)n * 122;
            rect(x, 43, 114, 24, PANEL);
            text(x + 6, 51, 1, enabled ? FILTERED : MUTED, names[n]);
            text(x + 79, 51, 1, enabled ? FILTERED : MUTED, enabled ? "ON" : "OFF");
        }
        text(16, 81, 1, MUTED, switches & 1 ? "FIR PATH DELAY 1.344 MS" : "FIR BYPASSED");
        if (switches & 8)
            text(264, 81, 1, MUTED, "ECHO REPEAT 170.7 MS");
        plot(dry, 118, scale, INPUT, "CLEAN INPUT");
        plot(wet, 248, scale, FILTERED, "SPEAKER OUTPUT");
        snprintf(detail, sizeof(detail), "PLOT SCALE %d PCM  /  48 KHZ", scale);
        text(16, 362, 1, MUTED, detail);
        if (!show_frame(device)) {
            fprintf(stderr, "HDMI scanout did not acknowledge the framebuffer.\n");
            return 1;
        }
        const uint32_t count = head(device);
        if (input_peak > max_input) max_input = input_peak;
        if (output_peak > max_output) max_output = output_peak;
        if (++displayed == 20) {
            printf("ADC sample %u, switches 0x%x, input peak %d, output peak %d\n",
                   count, switches, max_input, max_output);
            displayed = 0;
            max_input = 0;
            max_output = 0;
        }
        if (screenshot < (unsigned)argc && input_peak >= 768 &&
            (screenshot == 1 || count - last_capture >= RATE / 2)) {
            if (!ppm(argv[screenshot])) { perror("save HDMI frame"); return 1; }
            printf("Captured %s at ADC sample %u (switches 0x%x, input peak %d, output peak %d).\n",
                   argv[screenshot], count, switches, input_peak, output_peak);
            last_capture = count;
            ++screenshot;
        }
        sleep_ms(24);
    }
}
