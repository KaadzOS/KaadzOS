/*
 * Vendored from React Bits — https://reactbits.dev
 *
 * MIT + Commons Clause License Condition v1.0
 * Copyright (c) 2026 David Haz
 *
 * See ./LICENSE.md for the full licence. This component is used as part of
 * the KaadzOS website; it is not sold, sublicensed, or redistributed on its
 * own, in a bundle, or as a ported version.
 */

'use client';

import { useCallback, useEffect, useRef } from 'react';

import './ScrollExpand.css';

const clamp = (v, a, b) => (v < a ? a : v > b ? b : v);

const smoothstep = (edge0, edge1, x) => {
  const t = clamp((x - edge0) / (edge1 - edge0 || 1e-6), 0, 1);
  return t * t * (3 - 2 * t);
};

const ScrollExpand = ({
  src = '',
  sources,
  mediaType = 'image',
  poster = '',
  alt = '',
  width,
  height,
  title = '',
  scrollHint = '',
  startWidth = 42,
  startHeight = 58,
  startRadius = 24,
  endRadius = 0,
  mediaZoom = 1.35,
  scrollDistance = 1.2,
  holdDistance = 0.35,
  smoothing = 0.1,
  overlayScrim = 0.45,
  restScrim = 0,
  stageAspect = 0,
  stickyTop = 0,
  showFrame = false,
  useWindowScroll = false,
  enabled = true,
  children,
  className = '',
  style,
  ...rest
}) => {
  const rootRef = useRef(null);
  const trackRef = useRef(null);
  const stageRef = useRef(null);
  const frameRef = useRef(null);
  const mediaRef = useRef(null);
  const titleRef = useRef(null);
  const overlayRef = useRef(null);
  const scrimRef = useRef(null);
  const restScrimRef = useRef(null);
  const hintRef = useRef(null);
  const borderBoxRef = useRef(null);
  const borderTopRef = useRef(null);
  const borderBottomRef = useRef(null);
  const borderLeftRef = useRef(null);
  const borderRightRef = useRef(null);
  const cornerTLRef = useRef(null);
  const cornerTRRef = useRef(null);
  const cornerBLRef = useRef(null);
  const cornerBRRef = useRef(null);
  const stageSizeRef = useRef({ width: 0, height: 0 });

  const propsRef = useRef({});
  propsRef.current = {
    startWidth,
    startHeight,
    startRadius,
    endRadius,
    mediaZoom,
    scrollDistance,
    holdDistance,
    smoothing,
    overlayScrim,
    restScrim,
    stageAspect,
    stickyTop,
    showFrame,
    useWindowScroll,
    enabled
  };

  const applyProgress = useCallback(p => {
    const frame = frameRef.current;
    const media = mediaRef.current;
    if (!frame || !media) return;
    const c = propsRef.current;

    const e = smoothstep(0, 1, p);

    const w = c.startWidth + (100 - c.startWidth) * e;
    const h = c.startHeight + (100 - c.startHeight) * e;
    const ix = Math.max(0, (100 - w) / 2);
    const iy = Math.max(0, (100 - h) / 2);
    const r = c.startRadius + (c.endRadius - c.startRadius) * e;
    frame.style.clipPath = `inset(${iy}% ${ix}% ${iy}% ${ix}% round ${r}px)`;

    media.style.transform = `scale(${c.mediaZoom + (1 - c.mediaZoom) * e})`;

    if (c.showFrame && borderBoxRef.current) {
      const { width: stageW, height: stageH } = stageSizeRef.current;
      const ixPx = (ix / 100) * stageW;
      const iyPx = (iy / 100) * stageH;
      const sx = w / 100;
      const sy = h / 100;
      borderBoxRef.current.style.opacity = `${1 - 0.5 * e}`;
      if (borderTopRef.current) borderTopRef.current.style.transform = `translate3d(0, ${iyPx}px, 0) scaleX(${sx})`;
      if (borderBottomRef.current) borderBottomRef.current.style.transform = `translate3d(0, ${-iyPx}px, 0) scaleX(${sx})`;
      if (borderLeftRef.current) borderLeftRef.current.style.transform = `translate3d(${ixPx}px, 0, 0) scaleY(${sy})`;
      if (borderRightRef.current) borderRightRef.current.style.transform = `translate3d(${-ixPx}px, 0, 0) scaleY(${sy})`;

      const cornerFade = 1 - smoothstep(0.65, 1, e);
      if (cornerTLRef.current) {
        cornerTLRef.current.style.opacity = `${cornerFade}`;
        cornerTLRef.current.style.transform = `translate3d(${ixPx}px, ${iyPx}px, 0)`;
      }
      if (cornerTRRef.current) {
        cornerTRRef.current.style.opacity = `${cornerFade}`;
        cornerTRRef.current.style.transform = `translate3d(${-ixPx}px, ${iyPx}px, 0)`;
      }
      if (cornerBLRef.current) {
        cornerBLRef.current.style.opacity = `${cornerFade}`;
        cornerBLRef.current.style.transform = `translate3d(${ixPx}px, ${-iyPx}px, 0)`;
      }
      if (cornerBRRef.current) {
        cornerBRRef.current.style.opacity = `${cornerFade}`;
        cornerBRRef.current.style.transform = `translate3d(${-ixPx}px, ${-iyPx}px, 0)`;
      }
    }

    if (restScrimRef.current) {
      const veil = 1 - smoothstep(0.06, 0.72, p);
      restScrimRef.current.style.opacity = `${c.restScrim * veil}`;
    }

    if (scrimRef.current) scrimRef.current.style.opacity = `${c.overlayScrim * e}`;

    if (titleRef.current) {
      const out = smoothstep(0.18, 0.74, p);
      titleRef.current.style.opacity = `${1 - out}`;
      titleRef.current.style.transform = `translate3d(0, ${-32 * out}px, 0) scale(${1 + 0.05 * out})`;
    }

    if (hintRef.current) {
      const gone = smoothstep(0, 0.14, p);
      hintRef.current.style.opacity = `${1 - gone}`;
      hintRef.current.style.transform = `translate3d(0, ${8 * gone}px, 0)`;
    }

    if (overlayRef.current) {
      const inn = smoothstep(0.68, 1, p);
      overlayRef.current.style.opacity = `${inn}`;
      overlayRef.current.style.transform = `translate3d(0, ${18 * (1 - inn)}px, 0)`;
    }
  }, []);

  useEffect(() => {
    const root = rootRef.current;
    const track = trackRef.current;
    const stage = stageRef.current;
    if (!root || !track || !stage) return;

    const reduceMedia = window.matchMedia('(prefers-reduced-motion: reduce)');
    let reduceMotion = reduceMedia.matches;

    let raf = 0;
    let current = 0;
    let target = 0;
    let stageH = 0;
    let compactScroll = false;
    let running = false;

    const measure = () => {
      const c = propsRef.current;
      const availW = root.clientWidth || window.innerWidth;
      let stageW = availW;
      compactScroll = false;
      if (c.useWindowScroll) {
        const availH = Math.max(220, window.innerHeight - c.stickyTop);
        if (c.stageAspect > 0) {
          stageW = Math.min(availW, Math.round(availH * c.stageAspect));
          stageH = Math.round(stageW / c.stageAspect);
          compactScroll = stageH < availH * 0.55;
        } else {
          stageH = availH;
        }
      } else {
        stageH = root.clientHeight;
      }
      if (stageH <= 0) return;
      stageSizeRef.current = { width: stageW, height: stageH };
      stage.style.width = c.useWindowScroll && c.stageAspect > 0 ? `${stageW}px` : '';
      stage.style.marginInline = c.useWindowScroll && c.stageAspect > 0 ? 'auto' : '';
      stage.style.height = `${stageH}px`;
      stage.style.top = `${c.stickyTop}px`;
      track.style.height =
        reduceMotion || !c.enabled || compactScroll
          ? `${stageH}px`
          : `${stageH * (1 + Math.max(0, c.scrollDistance) + Math.max(0, c.holdDistance))}px`;

      stage.style.setProperty('--se-title-size', `${clamp(stageW * 0.065, 22, 76)}px`);
    };

    const readProgress = () => {
      const c = propsRef.current;
      if (!c.enabled || reduceMotion) return 1;
      if (compactScroll && c.useWindowScroll) {
        const rect = track.getBoundingClientRect();
        const startY = window.innerHeight * 0.88;
        const endY = Math.max(c.stickyTop + 16, window.innerHeight * 0.3);
        return clamp((startY - rect.top) / Math.max(1, startY - endY), 0, 1);
      }
      const span = stageH * Math.max(0.01, c.scrollDistance);
      if (c.useWindowScroll) {
        const top = track.getBoundingClientRect().top - c.stickyTop;
        return clamp(-top / span, 0, 1);
      }
      return clamp(root.scrollTop / span, 0, 1);
    };

    const tick = () => {
      const c = propsRef.current;
      const k = c.smoothing <= 0 ? 1 : 1 - Math.exp(-1 / (60 * c.smoothing));
      current += (target - current) * k;
      if (Math.abs(target - current) < 0.0004) {
        current = target;
        running = false;
      }
      applyProgress(current);
      raf = running ? requestAnimationFrame(tick) : 0;
    };

    const kick = () => {
      if (running) return;
      running = true;
      if (!raf) raf = requestAnimationFrame(tick);
    };

    const onScroll = () => {
      target = readProgress();
      if (propsRef.current.smoothing <= 0 || reduceMotion) {
        current = target;
        applyProgress(current);
        return;
      }
      kick();
    };

    const onResize = () => {
      reduceMotion = reduceMedia.matches;
      measure();
      target = readProgress();
      current = target;
      applyProgress(current);
    };

    measure();
    target = readProgress();
    current = target;
    applyProgress(current);

    const scroller = useWindowScroll ? window : root;
    scroller.addEventListener('scroll', onScroll, { passive: true });
    window.addEventListener('resize', onResize);
    reduceMedia.addEventListener?.('change', onResize);
    const ro = new ResizeObserver(onResize);
    ro.observe(root);

    return () => {
      if (raf) cancelAnimationFrame(raf);
      scroller.removeEventListener('scroll', onScroll);
      window.removeEventListener('resize', onResize);
      reduceMedia.removeEventListener?.('change', onResize);
      ro.disconnect();
    };
  }, [applyProgress, useWindowScroll]);

  const media =
    mediaType === 'video' ? (
      <video
        ref={mediaRef}
        className="scroll-expand__media"
        src={src}
        poster={poster}
        autoPlay
        muted
        loop
        playsInline
      />
    ) : sources?.length ? (
      <picture className="scroll-expand__picture">
        {sources.map(source => (
          <source key={source.type} type={source.type} srcSet={source.srcSet} sizes={source.sizes} />
        ))}
        <img
          ref={mediaRef}
          className="scroll-expand__media"
          src={src}
          alt={alt}
          width={width}
          height={height}
          decoding="async"
          draggable={false}
        />
      </picture>
    ) : (
      <img
        ref={mediaRef}
        className="scroll-expand__media"
        src={src}
        alt={alt}
        width={width}
        height={height}
        decoding="async"
        draggable={false}
      />
    );

  return (
    <div
      ref={rootRef}
      className={`scroll-expand ${useWindowScroll ? '' : 'scroll-expand--scroller'} ${className}`.trim()}
      style={style}
      {...rest}
    >
      <div ref={trackRef} className="scroll-expand__track">
        <div ref={stageRef} className="scroll-expand__stage">
          <div ref={frameRef} className="scroll-expand__frame">
            {media}
            {restScrim > 0 ? <div ref={restScrimRef} className="scroll-expand__rest-scrim" /> : null}
            <div ref={scrimRef} className="scroll-expand__scrim" />
            {children ? (
              <div ref={overlayRef} className="scroll-expand__overlay">
                {children}
              </div>
            ) : null}
          </div>
          {showFrame ? (
            <div ref={borderBoxRef} className="scroll-expand__hairlines" aria-hidden="true">
              <span ref={borderTopRef} className="scroll-expand__edge scroll-expand__edge--top" />
              <span ref={borderBottomRef} className="scroll-expand__edge scroll-expand__edge--bottom" />
              <span ref={borderLeftRef} className="scroll-expand__edge scroll-expand__edge--left" />
              <span ref={borderRightRef} className="scroll-expand__edge scroll-expand__edge--right" />
              <span ref={cornerTLRef} className="scroll-expand__corner scroll-expand__corner--tl" />
              <span ref={cornerTRRef} className="scroll-expand__corner scroll-expand__corner--tr" />
              <span ref={cornerBLRef} className="scroll-expand__corner scroll-expand__corner--bl" />
              <span ref={cornerBRRef} className="scroll-expand__corner scroll-expand__corner--br" />
            </div>
          ) : null}
          {title ? (
            <div ref={titleRef} className="scroll-expand__title">
              {title}
            </div>
          ) : null}
          {scrollHint ? (
            <div ref={hintRef} className="scroll-expand__hint">
              {scrollHint}
            </div>
          ) : null}
        </div>
      </div>
    </div>
  );
};

export default ScrollExpand;
