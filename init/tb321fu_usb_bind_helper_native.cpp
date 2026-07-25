#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#include <string>

#include <android-base/properties.h>

namespace {

constexpr char kKmsgPath[] = "/dev/kmsg";
constexpr char kUsbGadgetUdcPath[] = "/config/usb_gadget/g1/UDC";
constexpr char kUsbGadgetConfigPath[] = "/config/usb_gadget/g1/configs/b.1/strings/0x409/configuration";
constexpr char kUsbGadgetFunctionPath[] = "/config/usb_gadget/g1/functions/ffs.adb";
constexpr char kUsbGadgetFunctionLinkPath[] = "/config/usb_gadget/g1/configs/b.1/f1";
constexpr char kProcModulesPath[] = "/proc/modules";
constexpr char kPlatformSsusbPath[] = "/sys/bus/platform/devices/a600000.ssusb";
constexpr char kPlatformDwc3Path[] = "/sys/bus/platform/devices/a600000.dwc3";
constexpr char kPlatformDwc3DriverPath[] = "/sys/bus/platform/drivers/dwc3-msm";

struct InterestingModule {
    const char* proc_name;
    const char* log_name;
};

constexpr InterestingModule kInterestingModules[] = {
        {"dwc3_msm", "dwc3_msm"},
        {"phy_msm_ssusb_qmp", "phy_msm_ssusb_qmp"},
        {"phy_msm_snps_eusb2", "phy_msm_snps_eusb2"},
        {"ucsi_glink", "ucsi_glink"},
        {"repeater", "repeater"},
        {"repeater_qti_pmic_eusb2", "repeater_qti_pmic_eusb2"},
        {"repeater_i2c_eusb2_ptn3222", "repeater_i2c_eusb2_ptn3222"},
        {"redriver", "redriver"},
        {"ps5169", "ps5169"},
        {"nvt_36xxx", "nvt_36xxx"},
};

void LogKmsg(const char* fmt, ...) {
    int fd = TEMP_FAILURE_RETRY(open(kKmsgPath, O_WRONLY | O_CLOEXEC | O_NOFOLLOW));
    if (fd < 0) return;

    char buffer[512];
    va_list ap;
    va_start(ap, fmt);
    int len = vsnprintf(buffer, sizeof(buffer), fmt, ap);
    va_end(ap);
    if (len < 0) {
        close(fd);
        return;
    }
    size_t to_write = static_cast<size_t>(len);
    if (to_write >= sizeof(buffer)) {
        to_write = sizeof(buffer) - 1;
    }
    TEMP_FAILURE_RETRY(write(fd, buffer, to_write));
    close(fd);
}

void LogMarker(const char* marker) {
    LogKmsg("<0>TB321FU_BOOTMARK:%s\n", marker);
}

void EmitPersistentMarker(const char* marker) {
    android::base::SetProperty("sys.usb.ffs.tb321fu.marker", marker);
}

void LogErrno(const char* prefix, int err) {
    LogKmsg("<0>TB321FU_BOOTMARK:%s errno=%d(%s)\n", prefix, err, strerror(err));
    EmitPersistentMarker(prefix);
}

bool WriteValueNoTrunc(const char* path, const char* value, const char* fail_prefix) {
    int fd = TEMP_FAILURE_RETRY(open(path, O_WRONLY | O_CLOEXEC | O_NOFOLLOW));
    if (fd < 0) {
        int err = errno;
        LogErrno(fail_prefix, err);
        errno = err;
        return false;
    }

    const size_t len = strlen(value);
    ssize_t written = TEMP_FAILURE_RETRY(write(fd, value, len));
    if (written < 0) {
        int err = errno;
        close(fd);
        LogErrno(fail_prefix, err);
        errno = err;
        return false;
    }
    if (static_cast<size_t>(written) != len) {
        close(fd);
        LogKmsg("<0>TB321FU_BOOTMARK:%s short_write=%zd/%zu\n", fail_prefix, written, len);
        errno = EIO;
        return false;
    }

    close(fd);
    return true;
}

std::string ReadTrimmed(const char* path) {
    std::string value;
    int fd = TEMP_FAILURE_RETRY(open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW));
    if (fd < 0) {
        return value;
    }

    char buffer[128];
    ssize_t n = TEMP_FAILURE_RETRY(read(fd, buffer, sizeof(buffer) - 1));
    close(fd);
    if (n <= 0) {
        return value;
    }

    buffer[n] = '\0';
    value.assign(buffer);
    while (!value.empty() && (value.back() == '\n' || value.back() == '\r' || value.back() == ' ' ||
                              value.back() == '\t')) {
        value.pop_back();
    }
    return value;
}

std::string ReadTrimmedWithErrno(const char* path, int* err_out) {
    if (err_out != nullptr) *err_out = 0;
    std::string value;
    int fd = TEMP_FAILURE_RETRY(open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW));
    if (fd < 0) {
        if (err_out != nullptr) *err_out = errno;
        return value;
    }

    char buffer[128];
    ssize_t n = TEMP_FAILURE_RETRY(read(fd, buffer, sizeof(buffer) - 1));
    int saved_errno = errno;
    close(fd);
    if (n < 0) {
        if (err_out != nullptr) *err_out = saved_errno;
        return value;
    }
    if (n == 0) {
        return value;
    }

    buffer[n] = '\0';
    value.assign(buffer);
    while (!value.empty() && (value.back() == '\n' || value.back() == '\r' || value.back() == ' ' ||
                              value.back() == '\t')) {
        value.pop_back();
    }
    return value;
}

std::string ReadFileWithErrno(const char* path, size_t max_bytes, int* err_out) {
    if (err_out != nullptr) *err_out = 0;
    std::string value;
    int fd = TEMP_FAILURE_RETRY(open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW));
    if (fd < 0) {
        if (err_out != nullptr) *err_out = errno;
        return value;
    }

    value.resize(max_bytes);
    ssize_t n = TEMP_FAILURE_RETRY(read(fd, value.data(), value.size()));
    int saved_errno = errno;
    close(fd);
    if (n < 0) {
        if (err_out != nullptr) *err_out = saved_errno;
        value.clear();
        return value;
    }
    value.resize(static_cast<size_t>(n));
    return value;
}

void LogPathValue(const char* marker, const char* path) {
    int err = 0;
    std::string value = ReadTrimmedWithErrno(path, &err);
    if (err != 0) {
        LogKmsg("<0>TB321FU_BOOTMARK:%s <open_fail errno=%d(%s)>\n", marker, err, strerror(err));
        return;
    }
    if (value.empty()) {
        LogKmsg("<0>TB321FU_BOOTMARK:%s <empty>\n", marker);
        return;
    }
    LogKmsg("<0>TB321FU_BOOTMARK:%s %s\n", marker, value.c_str());
}

void LogDirEnumeration(const char* marker, const char* path) {
    DIR* dir = opendir(path);
    if (dir == nullptr) {
        LogKmsg("<0>TB321FU_BOOTMARK:%s <open_fail errno=%d(%s)>\n", marker, errno, strerror(errno));
        return;
    }

    struct dirent* entity;
    while ((entity = readdir(dir)) != nullptr) {
        if (strcmp(entity->d_name, ".") == 0 || strcmp(entity->d_name, "..") == 0) continue;
        LogKmsg("<0>TB321FU_BOOTMARK:%s %s\n", marker, entity->d_name);
        closedir(dir);
        return;
    }
    closedir(dir);
    LogKmsg("<0>TB321FU_BOOTMARK:%s <none>\n", marker);
}

void LogPathPresence(const char* marker, const char* path) {
    struct stat st {};
    if (TEMP_FAILURE_RETRY(stat(path, &st)) == 0) {
        LogKmsg("<0>TB321FU_BOOTMARK:%s present\n", marker);
        return;
    }
    LogKmsg("<0>TB321FU_BOOTMARK:%s <absent errno=%d(%s)>\n", marker, errno, strerror(errno));
}

bool ProcModulesContains(const std::string& proc_modules, const char* module_name) {
    std::string haystack = "\n";
    haystack += proc_modules;
    std::string needle = "\n";
    needle += module_name;
    needle += ' ';
    return haystack.find(needle) != std::string::npos;
}

void LogInterestingModules(const char* marker) {
    int err = 0;
    std::string proc_modules = ReadFileWithErrno(kProcModulesPath, 8192, &err);
    if (err != 0) {
        LogKmsg("<0>TB321FU_BOOTMARK:%s <open_fail errno=%d(%s)>\n", marker, err, strerror(err));
        return;
    }
    if (proc_modules.empty()) {
        LogKmsg("<0>TB321FU_BOOTMARK:%s <empty>\n", marker);
        return;
    }

    std::string loaded;
    for (const auto& module : kInterestingModules) {
        if (!ProcModulesContains(proc_modules, module.proc_name)) continue;
        if (!loaded.empty()) loaded += ',';
        loaded += module.log_name;
    }
    if (loaded.empty()) {
        LogKmsg("<0>TB321FU_BOOTMARK:%s <none>\n", marker);
        return;
    }
    LogKmsg("<0>TB321FU_BOOTMARK:%s %s\n", marker, loaded.c_str());
}

bool CurrentTokenIs(const std::string& value, const char* token) {
    std::string trimmed = value;
    while (!trimmed.empty() &&
           (trimmed.back() == '\n' || trimmed.back() == '\r' || trimmed.back() == ' ' ||
            trimmed.back() == '\t')) {
        trimmed.pop_back();
    }
    if (trimmed == token) {
        return true;
    }
    std::string bracketed = "[";
    bracketed += token;
    bracketed += "]";
    return trimmed.find(bracketed) != std::string::npos;
}

bool TypecPortLooksLikeActiveHost(const char* port_path, std::string* detail) {
    std::string partner_path = std::string(port_path) + "-partner";
    struct stat partner_stat {};
    if (TEMP_FAILURE_RETRY(stat(partner_path.c_str(), &partner_stat)) != 0) {
        return false;
    }

    std::string data_role_path = std::string(port_path) + "/data_role";
    std::string data_role = ReadTrimmed(data_role_path.c_str());
    if (!CurrentTokenIs(data_role, "host")) {
        return false;
    }

    std::string power_role_path = std::string(port_path) + "/power_role";
    std::string power_role = ReadTrimmed(power_role_path.c_str());
    if (power_role.empty()) {
        power_role = "<empty-or-read-fail>";
    }

    *detail = std::string(port_path) + " data_role=" + data_role + " power_role=" + power_role;
    return true;
}

bool ShouldPreserveUsbHostRole(std::string* detail) {
    constexpr const char* kTypecPorts[] = {"/sys/class/typec/port0", "/sys/class/typec/port1"};
    for (const char* port_path : kTypecPorts) {
        if (TypecPortLooksLikeActiveHost(port_path, detail)) {
            return true;
        }
    }
    return false;
}

}  // namespace

int main(int argc, char** argv) {
    if (argc != 3 || argv[1][0] == '\0' || argv[2][0] == '\0') {
        EmitPersistentMarker("USB_BIND_HELPER_NATIVE_BAD_ARGS");
        LogMarker("USB_BIND_HELPER_NATIVE_BAD_ARGS");
        return 1;
    }

    const char* controller = argv[1];
    const char* mode_path = argv[2];
    const std::string udc_state_path = std::string("/sys/class/udc/") + controller + "/state";

    EmitPersistentMarker("USB_BIND_HELPER_NATIVE_START");
    LogMarker("USB_BIND_HELPER_NATIVE_START");
    LogPathValue("USB_BIND_HELPER_MODE_CURRENT", mode_path);
    LogPathValue("USB_BIND_HELPER_UDC_STATE_CURRENT", udc_state_path.c_str());
    LogDirEnumeration("USB_BIND_HELPER_UDC_ENUM", "/sys/class/udc");
    LogInterestingModules("USB_BIND_HELPER_PROC_MODULES_CURRENT");
    LogPathPresence("USB_BIND_HELPER_DEV_SSUSB_CURRENT", kPlatformSsusbPath);
    LogPathPresence("USB_BIND_HELPER_DEV_DWC3_CURRENT", kPlatformDwc3Path);
    LogPathPresence("USB_BIND_HELPER_DRV_DWC3_MSM_CURRENT", kPlatformDwc3DriverPath);
    LogDirEnumeration("USB_BIND_HELPER_TYPEC_ENUM_CURRENT", "/sys/class/typec");
    LogDirEnumeration("USB_BIND_HELPER_USB_ROLE_ENUM_CURRENT", "/sys/class/usb_role");

    std::string host_detail;
    if (ShouldPreserveUsbHostRole(&host_detail)) {
        EmitPersistentMarker("USB_BIND_HELPER_MODE_PERIPHERAL_SKIP_HOST");
        LogKmsg("<0>TB321FU_BOOTMARK:USB_BIND_HELPER_MODE_PERIPHERAL_SKIP_HOST %s\n",
                host_detail.c_str());
        return 0;
    }

    std::string current_udc = ReadTrimmed(kUsbGadgetUdcPath);
    if (current_udc.empty()) {
        LogMarker("USB_BIND_HELPER_UDC_EMPTY");
    } else if (current_udc == "none") {
        LogMarker("USB_BIND_HELPER_UDC_NONE_ALREADY");
    } else {
        LogKmsg("<0>TB321FU_BOOTMARK:USB_BIND_HELPER_UDC_CURRENT %s\n", current_udc.c_str());
    }

    EmitPersistentMarker("USB_BIND_HELPER_PRE_UDC_NONE");
    LogMarker("USB_BIND_HELPER_PRE_UDC_NONE");
    if (!WriteValueNoTrunc(kUsbGadgetUdcPath, "none", "USB_BIND_HELPER_FAIL_UDC_NONE")) {
        if (errno == ENODEV) {
            LogMarker("USB_BIND_HELPER_UDC_NONE_ENODEV_CONTINUE");
        } else {
            return 1;
        }
    }
    EmitPersistentMarker("USB_BIND_HELPER_POST_UDC_NONE");
    LogMarker("USB_BIND_HELPER_POST_UDC_NONE");

    EmitPersistentMarker("USB_BIND_HELPER_PRE_RM_F1");
    LogMarker("USB_BIND_HELPER_PRE_RM_F1");
    if (unlink(kUsbGadgetFunctionLinkPath) != 0 && errno != ENOENT) {
        EmitPersistentMarker("USB_BIND_HELPER_FAIL_RM_F1");
        LogErrno("USB_BIND_HELPER_FAIL_RM_F1", errno);
        return 1;
    }
    EmitPersistentMarker("USB_BIND_HELPER_POST_RM_F1");
    LogMarker("USB_BIND_HELPER_POST_RM_F1");

    EmitPersistentMarker("USB_BIND_HELPER_PRE_CONFIG");
    LogMarker("USB_BIND_HELPER_PRE_CONFIG");
    if (!WriteValueNoTrunc(kUsbGadgetConfigPath, "adb", "USB_BIND_HELPER_FAIL_CONFIG")) {
        return 1;
    }
    EmitPersistentMarker("USB_BIND_HELPER_POST_CONFIG");
    LogMarker("USB_BIND_HELPER_POST_CONFIG");

    EmitPersistentMarker("USB_BIND_HELPER_PRE_LINK");
    LogMarker("USB_BIND_HELPER_PRE_LINK");
    if (symlink(kUsbGadgetFunctionPath, kUsbGadgetFunctionLinkPath) != 0) {
        EmitPersistentMarker("USB_BIND_HELPER_FAIL_LINK");
        LogErrno("USB_BIND_HELPER_FAIL_LINK", errno);
        return 1;
    }
    EmitPersistentMarker("USB_BIND_HELPER_POST_LINK");
    LogMarker("USB_BIND_HELPER_POST_LINK");

    EmitPersistentMarker("USB_BIND_HELPER_PRE_UDC_BIND");
    LogMarker("USB_BIND_HELPER_PRE_UDC_BIND");
    if (WriteValueNoTrunc(mode_path, "peripheral", "USB_BIND_HELPER_FAIL_MODE_PERIPHERAL")) {
        EmitPersistentMarker("USB_BIND_HELPER_MODE_PERIPHERAL_SET");
        LogMarker("USB_BIND_HELPER_MODE_PERIPHERAL_SET");
    }
    bool bind_ok = false;
    for (int attempt = 1; attempt <= 15; ++attempt) {
        if (WriteValueNoTrunc(kUsbGadgetUdcPath, controller, "USB_BIND_HELPER_FAIL_UDC_BIND")) {
            bind_ok = true;
            if (attempt > 1) {
                LogKmsg("<0>TB321FU_BOOTMARK:USB_BIND_HELPER_UDC_BIND_RETRY_OK %d\n", attempt);
            }
            break;
        }

        if (errno != EBUSY) {
            return 1;
        }

        std::string rebound_udc = ReadTrimmed(kUsbGadgetUdcPath);
        if (rebound_udc == controller) {
            LogMarker("USB_BIND_HELPER_UDC_BIND_EBUSY_ALREADY_BOUND");
            bind_ok = true;
            break;
        }
        if (!rebound_udc.empty()) {
            LogKmsg("<0>TB321FU_BOOTMARK:USB_BIND_HELPER_UDC_BIND_EBUSY_OTHER %s\n",
                    rebound_udc.c_str());
            return 1;
        }
        if (attempt == 15) {
            LogInterestingModules("USB_BIND_HELPER_PROC_MODULES_FINAL");
            LogPathPresence("USB_BIND_HELPER_DEV_SSUSB_FINAL", kPlatformSsusbPath);
            LogPathPresence("USB_BIND_HELPER_DEV_DWC3_FINAL", kPlatformDwc3Path);
            LogPathPresence("USB_BIND_HELPER_DRV_DWC3_MSM_FINAL", kPlatformDwc3DriverPath);
            LogDirEnumeration("USB_BIND_HELPER_TYPEC_ENUM_FINAL", "/sys/class/typec");
            LogDirEnumeration("USB_BIND_HELPER_USB_ROLE_ENUM_FINAL", "/sys/class/usb_role");
            LogMarker("USB_BIND_HELPER_UDC_BIND_EBUSY_EMPTY");
            return 1;
        }
        LogPathValue("USB_BIND_HELPER_MODE_RECHECK", mode_path);
        LogPathValue("USB_BIND_HELPER_UDC_STATE_RECHECK", udc_state_path.c_str());
        LogDirEnumeration("USB_BIND_HELPER_UDC_ENUM_RECHECK", "/sys/class/udc");
        if (WriteValueNoTrunc(mode_path, "peripheral", "USB_BIND_HELPER_FAIL_MODE_PERIPHERAL_RETRY")) {
            LogKmsg("<0>TB321FU_BOOTMARK:USB_BIND_HELPER_MODE_PERIPHERAL_RETRY %d\n", attempt);
        }
        LogKmsg("<0>TB321FU_BOOTMARK:USB_BIND_HELPER_UDC_BIND_EBUSY_RETRY %d\n", attempt);
        usleep(200000);
    }
    if (!bind_ok) {
        return 1;
    }
    EmitPersistentMarker("USB_BIND_HELPER_POST_UDC_BIND");
    LogMarker("USB_BIND_HELPER_POST_UDC_BIND");

    EmitPersistentMarker("USB_BIND_HELPER_BOUND");
    LogMarker("USB_BIND_HELPER_BOUND");
    return 0;
}
