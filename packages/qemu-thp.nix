{ qemu_kvm }:
qemu_kvm.overrideAttrs (o: {
  patches = o.patches ++ [ ./qemu-fd-ram-thp-align.patch ];
})
