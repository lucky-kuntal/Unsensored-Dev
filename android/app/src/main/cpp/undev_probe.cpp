#include <jni.h>
#include <dlfcn.h>
#include <unistd.h>
#include <vulkan/vulkan.h>

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace {

std::string readFileLimited(const char* path, size_t maxBytes = 65536) {
    std::ifstream in(path, std::ios::in | std::ios::binary);
    if (!in.is_open()) return {};
    std::string out;
    out.resize(maxBytes);
    in.read(&out[0], static_cast<std::streamsize>(maxBytes));
    out.resize(static_cast<size_t>(in.gcount()));
    return out;
}

long long parseProcKbValue(const std::string& content, const char* key) {
    std::istringstream iss(content);
    std::string line;
    const size_t keyLen = std::strlen(key);
    while (std::getline(iss, line)) {
        if (line.compare(0, keyLen, key) == 0 && line.size() > keyLen && line[keyLen] == ':') {
            const char* ptr = line.c_str() + keyLen + 1;
            while (*ptr && !std::isdigit(static_cast<unsigned char>(*ptr))) {
                ++ptr;
            }
            if (!*ptr) return -1;
            return std::strtoll(ptr, nullptr, 10) * 1024LL;
        }
    }
    return -1;
}

std::string parseCpuFeatures(const std::string& cpuinfo) {
    std::istringstream iss(cpuinfo);
    std::string line;
    std::string best;
    while (std::getline(iss, line)) {
        auto pos = line.find(':');
        if (pos == std::string::npos) continue;
        std::string key = line.substr(0, pos);
        while (!key.empty() && std::isspace(static_cast<unsigned char>(key.back()))) {
            key.pop_back();
        }
        if (key == "Features") {
            std::string val = line.substr(pos + 1);
            size_t start = val.find_first_not_of(" \t\r\n");
            if (start != std::string::npos) {
                val = val.substr(start);
                while (!val.empty() && std::isspace(static_cast<unsigned char>(val.back()))) {
                    val.pop_back();
                }
                if (val.size() > best.size()) {
                    best = val;
                }
            }
        }
    }
    return best;
}

bool readThermalZoneMaxCelsius(double& outMaxC) {
    double best = -1000.0;
    bool found = false;
    for (int i = 0; i < 40; ++i) {
        char typePath[96];
        char tempPath[96];
        std::snprintf(typePath, sizeof(typePath), "/sys/class/thermal/thermal_zone%d/type", i);
        std::snprintf(tempPath, sizeof(tempPath), "/sys/class/thermal/thermal_zone%d/temp", i);

        std::string tempStr = readFileLimited(tempPath, 64);
        if (tempStr.empty()) continue;

        std::string typeStr = readFileLimited(typePath, 64);
        for (char& c : typeStr) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));

        // Focus on CPU/GPU/SOC/skin zones when labeled; fallback to plausible readings.
        bool relevant = typeStr.empty() ||
                        typeStr.find("cpu") != std::string::npos ||
                        typeStr.find("soc") != std::string::npos ||
                        typeStr.find("gpu") != std::string::npos ||
                        typeStr.find("ap") != std::string::npos ||
                        typeStr.find("tsens") != std::string::npos ||
                        typeStr.find("skin") != std::string::npos;
        if (!relevant) continue;

        double raw = std::strtod(tempStr.c_str(), nullptr);
        double celsius = raw > 1000.0 ? (raw / 1000.0) : raw;
        if (celsius >= 15.0 && celsius <= 115.0) {
            if (!found || celsius > best) {
                best = celsius;
                found = true;
            }
        }
    }
    if (found) outMaxC = best;
    return found;
}

struct VkProbeResult {
    bool available = false;
    uint32_t instanceVersion = 0;
    uint32_t apiVersion = 0;
    uint32_t vendorId = 0;
    uint32_t deviceType = 0;
    uint32_t subgroupSize = 0;
    int32_t deviceCount = 0;
    std::string deviceName;
    std::string error;
};

VkProbeResult probeVulkanSafely() {
    VkProbeResult res;
    void* lib = dlopen("libvulkan.so", RTLD_NOW | RTLD_LOCAL);
    if (!lib) {
        res.error = "libvulkan.so unavailable";
        return res;
    }

    auto vkGetInstProcAddr = reinterpret_cast<PFN_vkGetInstanceProcAddr>(
        dlsym(lib, "vkGetInstanceProcAddr"));
    if (!vkGetInstProcAddr) {
        dlclose(lib);
        res.error = "vkGetInstanceProcAddr missing";
        return res;
    }

    auto enumVersion = reinterpret_cast<PFN_vkEnumerateInstanceVersion>(
        vkGetInstProcAddr(VK_NULL_HANDLE, "vkEnumerateInstanceVersion"));
    uint32_t instVer = VK_API_VERSION_1_0;
    if (enumVersion) {
        if (enumVersion(&instVer) != VK_SUCCESS) {
            instVer = VK_API_VERSION_1_0;
        }
    }
    res.instanceVersion = instVer;

    auto createInst = reinterpret_cast<PFN_vkCreateInstance>(
        vkGetInstProcAddr(VK_NULL_HANDLE, "vkCreateInstance"));
    if (!createInst) {
        dlclose(lib);
        res.error = "vkCreateInstance missing";
        return res;
    }

    VkApplicationInfo appInfo{};
    appInfo.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    appInfo.pApplicationName = "UnsensoredDevProbe";
    appInfo.applicationVersion = 1;
    appInfo.pEngineName = "UnsensoredDev";
    appInfo.engineVersion = 1;
    appInfo.apiVersion = (instVer >= VK_API_VERSION_1_1) ? VK_API_VERSION_1_1 : VK_API_VERSION_1_0;

    VkInstanceCreateInfo createInfo{};
    createInfo.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    createInfo.pApplicationInfo = &appInfo;

    VkInstance instance = VK_NULL_HANDLE;
    if (createInst(&createInfo, nullptr, &instance) != VK_SUCCESS || instance == VK_NULL_HANDLE) {
        dlclose(lib);
        res.error = "vkCreateInstance failed";
        return res;
    }

    auto destroyInst = reinterpret_cast<PFN_vkDestroyInstance>(
        vkGetInstProcAddr(instance, "vkDestroyInstance"));
    auto enumDevs = reinterpret_cast<PFN_vkEnumeratePhysicalDevices>(
        vkGetInstProcAddr(instance, "vkEnumeratePhysicalDevices"));
    auto getProps = reinterpret_cast<PFN_vkGetPhysicalDeviceProperties>(
        vkGetInstProcAddr(instance, "vkGetPhysicalDeviceProperties"));
    auto getProps2 = reinterpret_cast<PFN_vkGetPhysicalDeviceProperties2>(
        vkGetInstProcAddr(instance, "vkGetPhysicalDeviceProperties2"));

    uint32_t devCount = 0;
    if (enumDevs && enumDevs(instance, &devCount, nullptr) == VK_SUCCESS && devCount > 0) {
        res.deviceCount = static_cast<int32_t>(devCount);
        std::vector<VkPhysicalDevice> devs(devCount);
        if (enumDevs(instance, &devCount, devs.data()) == VK_SUCCESS && devCount > 0) {
            VkPhysicalDevice chosen = devs[0];
            if (getProps2 && res.instanceVersion >= VK_API_VERSION_1_1) {
                VkPhysicalDeviceSubgroupProperties subgroupProps{};
                subgroupProps.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_PROPERTIES;
                VkPhysicalDeviceProperties2 props2{};
                props2.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2;
                props2.pNext = &subgroupProps;
                getProps2(chosen, &props2);

                res.apiVersion = props2.properties.apiVersion;
                res.vendorId = props2.properties.vendorID;
                res.deviceType = static_cast<uint32_t>(props2.properties.deviceType);
                res.subgroupSize = subgroupProps.subgroupSize;
                res.deviceName = props2.properties.deviceName;
                res.available = true;
            } else if (getProps) {
                VkPhysicalDeviceProperties props{};
                getProps(chosen, &props);
                res.apiVersion = props.apiVersion;
                res.vendorId = props.vendorID;
                res.deviceType = static_cast<uint32_t>(props.deviceType);
                res.deviceName = props.deviceName;
                res.available = true;
            }
        }
    } else {
        res.error = "No Vulkan physical devices";
    }

    if (destroyInst) {
        destroyInst(instance, nullptr);
    }
    dlclose(lib);
    return res;
}

}  // namespace

extern "C" {

JNIEXPORT jlong JNICALL
Java_com_portableai_portable_1ai_1flutter_DeviceIntelligenceBridge_nativeGetPageSize(
    JNIEnv* /*env*/, jobject /*thiz*/) {
    return static_cast<jlong>(sysconf(_SC_PAGESIZE));
}

JNIEXPORT jstring JNICALL
Java_com_portableai_portable_1ai_1flutter_DeviceIntelligenceBridge_nativeGetProcSnapshot(
    JNIEnv* env, jobject /*thiz*/) {
    const std::string meminfo = readFileLimited("/proc/meminfo", 16384);
    const std::string status = readFileLimited("/proc/self/status", 16384);
    const std::string cpuinfo = readFileLimited("/proc/cpuinfo", 65536);

    const long long memTotal = parseProcKbValue(meminfo, "MemTotal");
    const long long memAvail = parseProcKbValue(meminfo, "MemAvailable");
    const long long swapTotal = parseProcKbValue(meminfo, "SwapTotal");
    const long long swapFree = parseProcKbValue(meminfo, "SwapFree");
    const long long vmRss = parseProcKbValue(status, "VmRSS");
    const long long vmSwap = parseProcKbValue(status, "VmSwap");
    const std::string features = parseCpuFeatures(cpuinfo);

    double maxThermalC = -1.0;
    const bool hasThermal = readThermalZoneMaxCelsius(maxThermalC);

    std::ostringstream out;
    out << "memTotal=" << memTotal << '\n'
        << "memAvailable=" << memAvail << '\n'
        << "swapTotal=" << swapTotal << '\n'
        << "swapFree=" << swapFree << '\n'
        << "vmRss=" << vmRss << '\n'
        << "vmSwap=" << vmSwap << '\n'
        << "cpuFeatures=" << features << '\n'
        << "thermalCelsius=" << (hasThermal ? std::to_string(maxThermalC) : "-1") << '\n';

    return env->NewStringUTF(out.str().c_str());
}

JNIEXPORT jstring JNICALL
Java_com_portableai_portable_1ai_1flutter_DeviceIntelligenceBridge_nativeProbeVulkan(
    JNIEnv* env, jobject /*thiz*/) {
    const VkProbeResult vk = probeVulkanSafely();
    std::ostringstream out;
    out << "available=" << (vk.available ? "1" : "0") << '\n'
        << "instanceVersion=" << vk.instanceVersion << '\n'
        << "apiVersion=" << vk.apiVersion << '\n'
        << "vendorId=" << vk.vendorId << '\n'
        << "deviceType=" << vk.deviceType << '\n'
        << "subgroupSize=" << vk.subgroupSize << '\n'
        << "deviceCount=" << vk.deviceCount << '\n'
        << "deviceName=" << vk.deviceName << '\n'
        << "error=" << vk.error << '\n';
    return env->NewStringUTF(out.str().c_str());
}

}  // extern "C"
