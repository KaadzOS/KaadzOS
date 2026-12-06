import { useState } from 'react';

import FlexCarousel from './FlexCarousel';

const proofFrames = [
  {
    src: '/shots/proof/bios.webp',
    alt: 'The KaadzOS live Sway desktop on a BIOS-booted QEMU machine, with Waybar, the Install button and the welcome terminal',
    title: 'Live session',
    subtitle: 'BIOS · KAADZOS_SWAY_READY'
  },
  {
    src: '/shots/proof/uefi.webp',
    alt: 'The KaadzOS live Sway desktop on a UEFI-booted QEMU machine, with the same Waybar and welcome terminal',
    title: 'Live session',
    subtitle: 'UEFI · KAADZOS_SWAY_READY'
  },
  {
    src: '/shots/proof/locale.webp',
    alt: 'Calamares location page with the world map rendered in the KaadzOS monochrome palette',
    title: 'Location',
    subtitle: 'Calamares · neutralised map'
  },
  {
    src: '/shots/proof/summary.webp',
    alt: 'Calamares summary showing a 12 GiB ext4 install on /dev/vda with the boot flag set',
    title: 'Summary',
    subtitle: '12 GiB · ext4 · boot'
  },
  {
    src: '/shots/proof/installing.webp',
    alt: 'Calamares installing slide in the KaadzOS AMOLED style, with the live squashfs being copied to disk',
    title: 'Installing',
    subtitle: 'Live squashfs → disk'
  },
  {
    src: '/shots/proof/installed.webp',
    alt: 'The installed KaadzOS desktop after first boot, with Waybar over the black wallpaper and no installer present',
    title: 'First boot',
    subtitle: 'KAADZOS_MODE installed'
  }
];

const canUseWebGL2 = () => {
  try {
    const canvas = document.createElement('canvas');
    const context = canvas.getContext('webgl2');
    if (!context) return false;
    context.getExtension('WEBGL_lose_context')?.loseContext();
    return true;
  } catch {
    return false;
  }
};

const ProofFallback = () => (
  <ol className="proof-fallback" aria-label="KaadzOS run evidence">
    {proofFrames.map((frame, index) => (
      <li key={frame.src}>
        <figure>
          <a href={frame.src} target="_blank" rel="noopener" aria-label={`Open ${frame.title} image`}>
            <img src={frame.src} alt={frame.alt} width="1280" height="800" loading="lazy" decoding="async" />
          </a>
          <figcaption>
            <span className="proof-fallback__title">
              <span className="mono proof-fallback__index" aria-hidden="true">
                {String(index + 1).padStart(2, '0')}
              </span>
              {frame.title}
            </span>
            <span className="mono proof-fallback__marker">{frame.subtitle}</span>
          </figcaption>
        </figure>
      </li>
    ))}
  </ol>
);

const ProofReel = () => {
  const [supported, setSupported] = useState(canUseWebGL2);

  if (!supported) return <ProofFallback />;

  return (
    <FlexCarousel
      items={proofFrames}
      preset="ribbon"
      intro="fade"
      cardHeight={0.58}
      gap={14}
      radius={0}
      squeeze={0.04}
      lensWidth={0.3}
      lensHeight={0.24}
      bend={0}
      reach={0.08}
      dispersion={0}
      liquid={0}
      followCursor={false}
      focusOnClick
      captions
      captureWheel={false}
      autoplay={false}
      ariaLabel="KaadzOS run evidence: six frames from the verification run"
      onUnsupported={() => setSupported(false)}
      className="proof-carousel__stage"
    />
  );
};

export default ProofReel;
