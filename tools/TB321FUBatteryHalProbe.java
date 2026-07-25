import android.os.IBinder;
import android.os.ServiceManager;

import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;

/**
 * Read-only diagnostic client for the Stock Lenovo battery AIDL HAL.
 *
 * The vendor AIDL classes are deliberately loaded at runtime so this helper
 * does not add the proprietary interface to the Lineage framework API surface.
 * It never invokes a setter.
 */
public final class TB321FUBatteryHalProbe {
    private static final String SERVICE =
            "vendor.lenovo.hardware.battery.IBattery/default";
    private static final String STUB =
            "vendor.lenovo.hardware.battery.IBattery$Stub";

    private TB321FUBatteryHalProbe() {}

    private static String readIntGetter(Object service, String name) {
        try {
            Method method = service.getClass().getMethod(name);
            method.setAccessible(true);
            return String.valueOf(method.invoke(service));
        } catch (InvocationTargetException e) {
            Throwable cause = e.getCause();
            return "error:" + (cause == null ? e : cause);
        } catch (Exception e) {
            return "error:" + e;
        }
    }

    public static void main(String[] args) throws Exception {
        IBinder binder = ServiceManager.checkService(SERVICE);
        if (binder == null) {
            throw new IllegalStateException("missing_service=" + SERVICE);
        }

        Class<?> stubClass = Class.forName(STUB);
        Object service = stubClass.getMethod("asInterface", IBinder.class)
                .invoke(null, binder);
        if (service == null) {
            throw new IllegalStateException("as_interface_failed=" + SERVICE);
        }

        System.out.println("service=" + SERVICE);
        System.out.println("descriptor=" + binder.getInterfaceDescriptor());
        System.out.println("getBypassLevel="
                + readIntGetter(service, "getBypassLevel"));
        System.out.println("getVirtualBypassBatteryLevel="
                + readIntGetter(service, "getVirtualBypassBatteryLevel"));
        System.out.println("getBatteryCapacity="
                + readIntGetter(service, "getBatteryCapacity"));
    }
}
