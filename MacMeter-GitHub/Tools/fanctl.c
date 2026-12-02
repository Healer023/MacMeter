/*
 * macmeter-fanctl — MacMeter 风扇控制辅助工具（root setuid）
 *
 * 用法:
 *   macmeter-fanctl status            打印风扇状态（架构/转速/上下限/目标/模式）
 *   macmeter-fanctl set <fan> <rpm>   设置第 <fan> 个风扇为手动模式并写目标转速
 *   macmeter-fanctl auto <fan>        恢复第 <fan> 个风扇为自动模式
 *   macmeter-fanctl purge             回收文件缓存
 *
 * 支持 Intel（FS! + fpe2）与 Apple Silicon（F0Md/F0md + flt）。
 * 所有键的类型在运行时经 KEYINFO 探测，绝不写死编码。
 *
 * 安全设计（setuid root 卫生）:
 *   - 参数严格校验（风扇序号 0-9，转速 100-20000 整数）
 *   - 不使用 system()，不依赖环境变量
 *   - 仅执行 SMC 风扇读写与 purge，无其他能力
 */
#include <IOKit/IOKitLib.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static io_connect_t g_conn = 0;

/* ---- 与内核 AppleSMC 对齐的 80 字节参数结构 ---- */
typedef struct {
    uint32_t key;           /* 0x00 */
    struct { uint8_t major, minor, build, reserved; uint16_t release; } vers; /* 0x04, 6B */
    uint16_t pad1;          /* 0x0A */
    struct { uint16_t version; uint16_t length; uint32_t cpu, gpu, mem; } plimit; /* 0x0C, 16B */
    struct { uint32_t dataSize; uint32_t dataType; uint8_t dataAttributes; } keyInfo; /* 0x1C, 12B */
    uint8_t result;         /* 0x28 */
    uint8_t status;         /* 0x29 */
    uint8_t data8;          /* 0x2A */
    uint8_t pad5;           /* 0x2B */
    uint32_t data32;        /* 0x2C */
    uint8_t bytes[32];      /* 0x30 */
} SMCKeyData;

_Static_assert(sizeof(SMCKeyData) == 80, "SMCKeyData 必须为 80 字节");

#define KERNEL_INDEX_SMC 2
#define SMC_CMD_READ_KEYINFO 9
#define SMC_CMD_READ_BYTES 5
#define SMC_CMD_WRITE_BYTES 6

static uint32_t fourcc(const char *s) {
    uint32_t v = 0;
    for (int i = 0; i < 4 && s[i]; i++) v = (v << 8) | (uint8_t)s[i];
    return v;
}

static int smc_call(SMCKeyData *in, SMCKeyData *out) {
    size_t outSize = 80;
    kern_return_t kr = IOConnectCallStructMethod(g_conn, KERNEL_INDEX_SMC,
                                                 in, sizeof(SMCKeyData), out, &outSize);
    return (kr == KERN_SUCCESS && out->result == 0) ? 0 : -1;
}

static int smc_keyinfo(const char *key, uint32_t *sizeOut, uint32_t *typeOut) {
    SMCKeyData in, out;
    memset(&in, 0, sizeof(in)); memset(&out, 0, sizeof(out));
    in.key = fourcc(key);
    in.data8 = SMC_CMD_READ_KEYINFO;
    if (smc_call(&in, &out) != 0) return -1;
    if (out.keyInfo.dataSize == 0 || out.keyInfo.dataSize > 32) return -1;
    if (sizeOut) *sizeOut = out.keyInfo.dataSize;
    if (typeOut) *typeOut = out.keyInfo.dataType;
    return 0;
}

static int key_exists(const char *key) {
    return smc_keyinfo(key, NULL, NULL) == 0;
}

static int smc_read(const char *key, uint8_t *out, uint32_t outMax, uint32_t *typeOut) {
    uint32_t ds = 0, type = 0;
    if (smc_keyinfo(key, &ds, &type) != 0) return -1;
    if (ds > outMax) return -1;
    if (typeOut) *typeOut = type;

    SMCKeyData in, out1;
    memset(&in, 0, sizeof(in)); memset(&out1, 0, sizeof(out1));
    in.key = fourcc(key);
    in.data8 = SMC_CMD_READ_BYTES;
    in.keyInfo.dataSize = ds;
    if (smc_call(&in, &out1) != 0) return -1;
    memcpy(out, out1.bytes, ds);
    return (int)ds;
}

static int smc_write(const char *key, uint32_t type, const uint8_t *bytes, uint32_t size) {
    SMCKeyData in, out;
    memset(&in, 0, sizeof(in)); memset(&out, 0, sizeof(out));
    in.key = fourcc(key);
    in.data8 = SMC_CMD_WRITE_BYTES;
    in.keyInfo.dataSize = size;
    in.keyInfo.dataType = type;
    memcpy(in.bytes, bytes, size);
    return smc_call(&in, &out);
}

/* 按 key 的实际类型读取数值：flt(小端) / fpe2 / sp78 / ui8 / ui16 */
static double smc_number(const char *key, int *ok) {
    uint8_t b[8] = {0}; uint32_t t = 0;
    int n = smc_read(key, b, sizeof(b), &t);
    if (n <= 0) { if (ok) *ok = 0; return -1; }
    if (ok) *ok = 1;
    if (t == fourcc("flt ") && n >= 4) {
        float f; memcpy(&f, b, 4); return (double)f;
    }
    if (t == fourcc("fpe2") && n >= 2) {
        return (double)((uint16_t)((uint16_t)b[0] << 8 | b[1])) / 4.0;
    }
    if (t == fourcc("sp78") && n >= 2) {
        int16_t s = (int16_t)((uint16_t)b[0] << 8 | b[1]); return (double)s / 256.0;
    }
    if (n == 1) return (double)b[0];
    if (n == 2) return (double)((uint16_t)b[0] << 8 | b[1]);
    return -1;
}

/* 按 key 的实际类型写入数值 */
static int smc_write_number(const char *key, double value, uint32_t forcedType) {
    uint32_t size = 0, type = 0;
    if (smc_keyinfo(key, &size, &type) != 0) return -1;
    if (forcedType) type = forcedType;
    uint8_t b[8] = {0};
    uint32_t n = 0;
    if (type == fourcc("flt ") && size >= 4) {
        float f = (float)value; memcpy(b, &f, 4); n = 4;
    } else if (type == fourcc("fpe2") && size >= 2) {
        uint16_t v = (uint16_t)(value * 4.0 + 0.5);
        b[0] = (uint8_t)(v >> 8); b[1] = (uint8_t)(v & 0xff); n = 2;
    } else if (type == fourcc("ui8 ") && size >= 1) {
        b[0] = (uint8_t)value; n = 1;
    } else if (type == fourcc("ui16") && size >= 2) {
        uint16_t v = (uint16_t)value;
        b[0] = (uint8_t)(v >> 8); b[1] = (uint8_t)(v & 0xff); n = 2;
    } else {
        return -1;
    }
    return smc_write(key, type, b, n);
}

/* Apple Silicon 模式键大小写逐代变化，运行时探测 */
static const char *mode_key(int fan) {
    static char k[8];
    snprintf(k, sizeof(k), "F%dMd", fan);
    if (key_exists(k)) return k;
    snprintf(k, sizeof(k), "F%dmd", fan);
    if (key_exists(k)) return k;
    return NULL;
}

static int is_apple_silicon(void) { return !key_exists("FS! "); }

static int set_manual(int fan) {
    if (is_apple_silicon()) {
        const char *mk = mode_key(fan);
        if (!mk) return -1;
        return smc_write_number(mk, 1, 0);
    }
    int ok = 0;
    uint8_t b[2] = {0}; uint32_t type = 0;
    smc_read("FS! ", b, 2, &type);
    uint16_t mask = (uint16_t)((uint16_t)b[0] << 8 | b[1]);
    mask |= (uint16_t)(1u << fan);
    b[0] = (uint8_t)(mask >> 8); b[1] = (uint8_t)(mask & 0xff);
    return smc_write("FS! ", fourcc("ui16"), b, 2);
}

static int set_auto(int fan) {
    if (is_apple_silicon()) {
        const char *mk = mode_key(fan);
        if (!mk) return -1;
        return smc_write_number(mk, 0, 0);
    }
    int ok = 0;
    uint8_t b[2] = {0}; uint32_t type = 0;
    smc_read("FS! ", b, 2, &type);
    uint16_t mask = (uint16_t)((uint16_t)b[0] << 8 | b[1]);
    mask &= (uint16_t)~(1u << fan);
    b[0] = (uint8_t)(mask >> 8); b[1] = (uint8_t)(mask & 0xff);
    return smc_write("FS! ", fourcc("ui16"), b, 2);
}

static int open_smc(void) {
    io_iterator_t iter = 0;
    kern_return_t kr = IOServiceGetMatchingServices(kIOMainPortDefault,
                                                    IOServiceMatching("AppleSMC"), &iter);
    if (kr != KERN_SUCCESS) return -1;
    io_object_t dev = IOIteratorNext(iter);
    IOObjectRelease(iter);
    if (!dev) return -1;
    kr = IOServiceOpen(dev, mach_task_self(), 0, &g_conn);
    IOObjectRelease(dev);
    return kr == KERN_SUCCESS ? 0 : -1;
}

static int cmd_status(void) {
    printf("arch=%s\n", is_apple_silicon() ? "apple_silicon" : "intel");
    for (int i = 0; i < 10; i++) {
        char k[8];
        snprintf(k, sizeof(k), "F%dAc", i);
        int ok = 0;
        double rpm = smc_number(k, &ok);
        if (!ok || rpm <= 0) continue;
        snprintf(k, sizeof(k), "F%dMn", i);
        double mn = smc_number(k, &ok);
        snprintf(k, sizeof(k), "F%dMx", i);
        double mx = smc_number(k, &ok);
        snprintf(k, sizeof(k), "F%dTg", i);
        double tg = smc_number(k, &ok);
        const char *mk = mode_key(i);
        double mode = mk ? smc_number(mk, &ok) : -1;
        printf("fan%d rpm=%.0f min=%.0f max=%.0f target=%.0f mode=%.0f\n",
               i, rpm, mn, mx, tg, mode);
    }
    return 0;
}

static int cmd_set(int fan, int rpm) {
    char key[8];
    int ok = 0;
    snprintf(key, sizeof(key), "F%dMn", fan);
    double mn = smc_number(key, &ok);
    if (!ok || mn < 100) mn = 1000;
    snprintf(key, sizeof(key), "F%dMx", fan);
    double mx = smc_number(key, &ok);
    if (!ok || mx <= mn) mx = 6500;
    double target = rpm;
    if (target < mn) target = mn;
    if (target > mx) target = mx;

    /* M3/M4：thermalmonitord 可能持有风扇；Ftst 存在时先解锁再重试 */
    int unlocked = 0;
    if (is_apple_silicon() && key_exists("Ftst")) {
        if (smc_write_number("Ftst", 1, 0) == 0) {
            unlocked = 1;
            sleep(3);
        }
    }
    if (set_manual(fan) != 0) {
        printf("ERR cannot set manual mode (need root / firmware lock)\n");
        return 1;
    }
    snprintf(key, sizeof(key), "F%dTg", fan);
    if (smc_write_number(key, target, 0) != 0) {
        printf("ERR write %s\n", key);
        return 1;
    }
    printf("OK fan%d target=%.0f unlocked=%d\n", fan, target, unlocked);
    return 0;
}

int main(int argc, char **argv) {
    if (geteuid() != 0) { printf("ERR need root (setuid missing?)\n"); return 2; }
    if (open_smc() != 0) { printf("ERR cannot open AppleSMC\n"); return 2; }

    if (argc == 2 && strcmp(argv[1], "status") == 0) return cmd_status();
    if (argc == 4 && strcmp(argv[1], "set") == 0) {
        int fan = atoi(argv[2]);
        int rpm = atoi(argv[3]);
        if (fan < 0 || fan > 9 || rpm < 100 || rpm > 20000) { printf("ERR args\n"); return 2; }
        return cmd_set(fan, rpm);
    }
    if (argc == 3 && strcmp(argv[1], "auto") == 0) {
        int fan = atoi(argv[2]);
        if (fan < 0 || fan > 9) { printf("ERR args\n"); return 2; }
        if (set_auto(fan) != 0) { printf("ERR restore auto\n"); return 1; }
        printf("OK fan%d auto\n", fan);
        return 0;
    }
    if (argc == 2 && strcmp(argv[1], "purge") == 0) {
        execl("/usr/sbin/purge", "purge", (char *)NULL);
        printf("ERR exec /usr/sbin/purge\n");
        return 1;
    }
    printf("usage: macmeter-fanctl status | set <fan> <rpm> | auto <fan> | purge\n");
    return 2;
}
