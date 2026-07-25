# TB321FU vendor ramdisk module overrides

This directory is intentionally empty unless a reviewed bring-up lane stages a
device-owned replacement kernel module.

Currently supported overrides:

```text
msm_geni_serial.ko
ucsi_glink.ko
```

When `ucsi_glink.ko` is present here, `BoardConfig.mk` filters out the stock
prebuilt `prebuilt/vendor_ramdisk/lib/modules/ucsi_glink.ko` and packages this
override module instead. This is the intended path for a source-built
AWINIC/GPIO359 speaker-lane UCSI module after ABI and runtime review.

When `msm_geni_serial.ko` is present, the same hook packages the source-built
Kirby serial driver that avoids taking a nested runtime-PM reference while its
deep-sleep resume callback reconfigures the Bluetooth UART baud rate.

Do not place stock vendor blobs here. Use this only for reviewed device-owned
replacement modules.
