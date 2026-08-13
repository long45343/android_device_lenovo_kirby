# TB321FU vendor ramdisk module overrides

This directory is intentionally empty unless a reviewed bring-up lane stages a
device-owned replacement kernel module.

Currently supported overrides:

```text
dwc3-msm.ko
msm_geni_serial.ko
ucsi_glink.ko
```

`dwc3-msm.ko` is the retained M8.365 Stock-ELF compatibility patch. It drops
the stale DEVICE bounce after a successful HOST transition on the accepted
Port0 accessory path. Unlike the other two overrides, it is not reproduced
from the current Lenovo source workspace; replace it only with a reviewed
source-built equivalent after Port0/Port1, gadget, accessory, charging,
vendor_boot, module/KMI, and AVB validation.

When `ucsi_glink.ko` is present here, `BoardConfig.mk` filters out the stock
prebuilt `prebuilt/vendor_ramdisk/lib/modules/ucsi_glink.ko` and packages this
override module instead. This is the intended path for a source-built
AWINIC/GPIO359 speaker-lane UCSI module after ABI and runtime review.

When `msm_geni_serial.ko` is present, the same hook packages the source-built
Kirby serial driver that avoids taking a nested runtime-PM reference while its
deep-sleep resume callback reconfigures the Bluetooth UART baud rate.

Do not place stock vendor blobs here. Use this only for reviewed device-owned
replacement modules.

Current SHA-256 values and the provenance/update procedure are maintained in
`device/lenovo/kirby/documents/20260810_m9.671_vendor_device_kernel_maintenance_guide.md`.
`BoardConfig.mk` packages every `*.ko` in this directory by basename, so this
README and the actual wildcard result must be updated together.
