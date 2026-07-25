import android.os.IBinder;
import android.os.ServiceManager;

import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;

/**
 * Guarded runtime test for the Stock game-bypass battery HAL contract.
 *
 * This is not a user-facing toggle. It refuses to run unless USB input is
 * online and both controls are in their normal baseline state, enables charge
 * disable for one second, and restores the normal state in a finally block.
 */
public final class TB321FUBatteryHalControlledTest {
    private static final String SERVICE =
            "vendor.lenovo.hardware.battery.IBattery/default";
    private static final String STUB =
            "vendor.lenovo.hardware.battery.IBattery$Stub";
    private static final Path USB_ONLINE =
            Path.of("/sys/class/power_supply/usb/online");
    private static final Path INPUT_SUSPEND =
            Path.of("/sys/class/power_supply/usb/input_suspend");
    private static final Path CHARGING_ENABLE =
            Path.of("/sys/class/power_supply/battery/charging_enable");

    private TB321FUBatteryHalControlledTest() {}

    private static String read(Path path) throws Exception {
        return Files.readString(path).trim();
    }

    private static boolean callBooleanSetter(
            Object service, String name, boolean value) throws Exception {
        Method method = service.getClass().getMethod(name, boolean.class);
        method.setAccessible(true);
        return (Boolean) method.invoke(service, value);
    }

    private static void requireState(
            String phase, String usbOnline, String inputSuspend,
            String chargingEnable) throws Exception {
        String actualUsbOnline = read(USB_ONLINE);
        String actualInputSuspend = read(INPUT_SUSPEND);
        String actualChargingEnable = read(CHARGING_ENABLE);
        System.out.println(phase + "_usb_online=" + actualUsbOnline);
        System.out.println(phase + "_input_suspend=" + actualInputSuspend);
        System.out.println(phase + "_charging_enable=" + actualChargingEnable);
        if (!usbOnline.equals(actualUsbOnline)
                || !inputSuspend.equals(actualInputSuspend)
                || !chargingEnable.equals(actualChargingEnable)) {
            throw new IllegalStateException(phase + "_state_mismatch");
        }
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 1 || !"--controlled-game-bypass-test".equals(args[0])) {
            throw new IllegalArgumentException(
                    "explicit --controlled-game-bypass-test required");
        }

        IBinder binder = ServiceManager.checkService(SERVICE);
        if (binder == null) {
            throw new IllegalStateException("missing_service=" + SERVICE);
        }
        Object service = Class.forName(STUB)
                .getMethod("asInterface", IBinder.class)
                .invoke(null, binder);
        if (service == null) {
            throw new IllegalStateException("as_interface_failed=" + SERVICE);
        }

        requireState("before", "1", "0", "1");
        String classification = "stock_game_bypass_hal_unclassified";
        try {
            boolean inputResult =
                    callBooleanSetter(service, "setUsbSupplyDisabled", false);
            boolean chargeResult =
                    callBooleanSetter(service, "setBatteryChargeDisabled", true);
            System.out.println("enable_input_result=" + inputResult);
            System.out.println("enable_charge_result=" + chargeResult);
            Thread.sleep(1000);
            String enabledUsbOnline = read(USB_ONLINE);
            String enabledInputSuspend = read(INPUT_SUSPEND);
            String enabledChargingEnable = read(CHARGING_ENABLE);
            System.out.println("enabled_usb_online=" + enabledUsbOnline);
            System.out.println("enabled_input_suspend=" + enabledInputSuspend);
            System.out.println("enabled_charging_enable=" + enabledChargingEnable);
            if ("1".equals(enabledUsbOnline)
                    && "0".equals(enabledInputSuspend)
                    && "0".equals(enabledChargingEnable)) {
                classification = "stock_game_bypass_hal_contract_pass";
            } else if ("1".equals(enabledUsbOnline)
                    && "0".equals(enabledInputSuspend)
                    && "1".equals(enabledChargingEnable)) {
                classification = "stock_game_bypass_hal_setter_noop";
            } else {
                classification = "stock_game_bypass_hal_unexpected_transient_state";
            }
        } finally {
            boolean restoreChargeResult =
                    callBooleanSetter(service, "setBatteryChargeDisabled", false);
            boolean restoreInputResult =
                    callBooleanSetter(service, "setUsbSupplyDisabled", false);
            Thread.sleep(1000);
            System.out.println("restore_charge_result=" + restoreChargeResult);
            System.out.println("restore_input_result=" + restoreInputResult);
            requireState("restored", "1", "0", "1");
        }
        System.out.println("classification=" + classification);
    }
}
