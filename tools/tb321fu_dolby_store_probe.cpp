#include <android/hardware/media/c2/1.0/IComponentStore.h>

#include <cstdint>
#include <iostream>
#include <string>

using android::hardware::Return;
using android::hardware::hidl_vec;
using android::hardware::media::c2::V1_0::IComponentStore;
using android::hardware::media::c2::V1_0::Status;
using android::sp;

int main(int argc, char** argv) {
    const std::string instance = argc > 1 ? argv[1] : "default9";
    const std::string expectedComponent =
            argc > 2 ? argv[2] : "c2.dolby.decoder.hevc";

    sp<IComponentStore> store = IComponentStore::getService(instance);
    if (store == nullptr) {
        std::cerr << "store_found=false\n";
        return 2;
    }
    std::cout << "store_found=true\n";
    std::cout << "store_instance=" << instance << '\n';

    Status status = Status::CORRUPTED;
    bool callbackCalled = false;
    bool componentFound = false;
    size_t componentCount = 0;
    Return<void> transaction = store->listComponents(
            [&](Status callbackStatus,
                const hidl_vec<IComponentStore::ComponentTraits>& traits) {
                callbackCalled = true;
                status = callbackStatus;
                componentCount = traits.size();
                for (const auto& trait : traits) {
                    std::cout << "component=" << trait.name.c_str()
                              << " media_type=" << trait.mediaType.c_str()
                              << " rank=" << trait.rank << '\n';
                    if (trait.name == expectedComponent) {
                        componentFound = true;
                    }
                }
            });

    std::cout << "transaction_ok=" << (transaction.isOk() ? "true" : "false") << '\n';
    if (!transaction.isOk()) {
        std::cerr << "transaction_error=" << transaction.description().c_str() << '\n';
        return 3;
    }

    std::cout << "callback_called=" << (callbackCalled ? "true" : "false") << '\n';
    std::cout << "status=" << static_cast<uint32_t>(status) << '\n';
    std::cout << "component_count=" << componentCount << '\n';
    std::cout << "expected_component=" << expectedComponent << '\n';
    std::cout << "expected_component_found=" << (componentFound ? "true" : "false") << '\n';

    if (!callbackCalled || status != Status::OK || !componentFound) {
        return 4;
    }

    Status interfaceStatus = Status::CORRUPTED;
    bool interfaceCallbackCalled = false;
    bool interfaceCreated = false;
    Return<void> interfaceTransaction = store->createInterface(
            expectedComponent,
            [&](Status callbackStatus, const sp<android::hardware::media::c2::V1_0::
                                               IComponentInterface>& interface) {
                interfaceCallbackCalled = true;
                interfaceStatus = callbackStatus;
                interfaceCreated = interface != nullptr;
            });

    std::cout << "create_interface_transaction_ok="
              << (interfaceTransaction.isOk() ? "true" : "false") << '\n';
    if (!interfaceTransaction.isOk()) {
        std::cerr << "create_interface_transaction_error="
                  << interfaceTransaction.description().c_str() << '\n';
        return 5;
    }
    std::cout << "create_interface_callback_called="
              << (interfaceCallbackCalled ? "true" : "false") << '\n';
    std::cout << "create_interface_status=" << static_cast<uint32_t>(interfaceStatus) << '\n';
    std::cout << "create_interface_succeeded=" << (interfaceCreated ? "true" : "false") << '\n';

    return interfaceCallbackCalled && interfaceStatus == Status::OK && interfaceCreated ? 0 : 6;
}
