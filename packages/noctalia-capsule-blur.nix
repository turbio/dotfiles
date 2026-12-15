{ noctalia }:
noctalia.overrideAttrs (o: {
  patches = (o.patches or [ ]) ++ [ ./noctalia-capsule-blur.patch ];
})
