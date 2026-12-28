# The kernel's own virtio_rtc driver, which kernel/config leaves out. In a VM
# with QEMU's virtio-rtc device it adds a /dev/ptp* that reads the host's clock.
# Built on its own, as changing the configuration compiles the whole kernel. For
# boot.extraModulePackages; obsolete once the shared build has VIRTIO_RTC=m.
{ lib, kernel }:
kernel.stdenv.mkDerivation {
  pname = "virtio-rtc";
  inherit (kernel) version src;
  __structuredAttrs = true;
  # Only the driver, not the whole kernel.
  unpackPhase = ''
    runHook preUnpack
    tar -xf "$src" --strip-components=3 --wildcards '*/drivers/virtio/virtio_rtc_*'
    runHook postUnpack
  '';
  nativeBuildInputs = kernel.moduleBuildDependencies;
  hardeningDisable = [ "pic" ];
  # Kconfig's defaults, which it does not apply to a module built on its own.
  postPatch = ''
    cat > Kbuild <<'END'
    obj-m := virtio_rtc.o
    virtio_rtc-y := virtio_rtc_driver.o virtio_rtc_ptp.o virtio_rtc_arm.o virtio_rtc_class.o
    ccflags-y := -DCONFIG_VIRTIO_RTC_PTP=1 -DCONFIG_VIRTIO_RTC_ARM=1 -DCONFIG_VIRTIO_RTC_CLASS=1
    END
  '';
  makeFlags = kernel.commonMakeFlags;
  env.kernelBuild = "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build";
  buildPhase = ''
    runHook preBuild
    make "''${makeFlags[@]}" -C "$kernelBuild" M="$PWD" modules
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    make "''${makeFlags[@]}" -C "$kernelBuild" M="$PWD" INSTALL_MOD_PATH="$out" INSTALL_MOD_DIR=extra modules_install
    runHook postInstall
  '';
  meta = {
    description = "Linux driver for virtio-rtc, a clock from the VM's host";
    license = lib.licenses.gpl2Plus;
    platforms = [ "aarch64-linux" ];
  };
}
