import React from 'react';
import { AbsoluteFill, interpolate, useCurrentFrame, useVideoConfig } from 'remotion';
import { COLORS } from '../theme';

type AmbientBackgroundProps = {
  variant: 'light' | 'dark';
  children?: React.ReactNode;
};

const PARTICLES = [
  { x: 110, y: 240, size: 5, speed: 34, phase: 0.2 },
  { x: 580, y: 380, size: 4, speed: 26, phase: 1.4 },
  { x: 240, y: 620, size: 6, speed: 40, phase: 2.1 },
  { x: 630, y: 810, size: 4, speed: 30, phase: 0.9 },
  { x: 150, y: 980, size: 5, speed: 36, phase: 3.2 },
  { x: 480, y: 1120, size: 6, speed: 28, phase: 2.7 },
  { x: 350, y: 180, size: 4, speed: 32, phase: 1.9 },
  { x: 660, y: 560, size: 5, speed: 38, phase: 0.6 },
];

export const AmbientBackground: React.FC<AmbientBackgroundProps> = ({ variant, children }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const isLight = variant === 'light';
  const bgColor = isLight ? COLORS.lightBg : COLORS.darkBg;

  const blob1X = interpolate(Math.sin(t * 1.1), [-1, 1], [-100, 140]);
  const blob1Y = interpolate(Math.cos(t * 0.85), [-1, 1], [-140, 90]);
  const blob1Scale = interpolate(Math.sin(t * 0.9), [-1, 1], [0.95, 1.12]);

  const blob2X = interpolate(Math.cos(t * 0.95), [-1, 1], [-120, 120]);
  const blob2Y = interpolate(Math.sin(t * 0.75), [-1, 1], [-80, 160]);
  const blob2Scale = interpolate(Math.cos(t * 0.8), [-1, 1], [0.92, 1.1]);

  return (
    <AbsoluteFill style={{ backgroundColor: bgColor, overflow: 'hidden' }}>
      {/* Subtle architectural dot grid */}
      <div
        style={{
          position: 'absolute',
          inset: 0,
          backgroundImage: isLight
            ? 'radial-gradient(rgba(17, 24, 28, 0.065) 1.5px, transparent 1.5px)'
            : 'radial-gradient(rgba(163, 247, 69, 0.085) 1.5px, transparent 1.5px)',
          backgroundSize: '36px 36px',
          backgroundPosition: `${Math.sin(t * 0.3) * 10}px ${t * 12}px`,
          pointerEvents: 'none',
        }}
      />

      {/* Top-right / upper glowing lime blob */}
      <div
        style={{
          position: 'absolute',
          top: -190 + blob1Y,
          right: -170 + blob1X,
          width: 680,
          height: 680,
          borderRadius: '50%',
          transform: `scale(${blob1Scale})`,
          background: isLight
            ? 'radial-gradient(circle, rgba(140, 230, 46, 0.58) 0%, rgba(140, 230, 46, 0.2) 45%, rgba(140, 230, 46, 0) 72%)'
            : 'radial-gradient(circle, rgba(140, 230, 46, 0.32) 0%, rgba(30, 110, 45, 0.24) 48%, rgba(4, 28, 13, 0) 74%)',
          filter: 'blur(42px)',
          pointerEvents: 'none',
        }}
      />

      {/* Bottom-left glowing emerald/lime blob */}
      <div
        style={{
          position: 'absolute',
          bottom: -230 + blob2Y,
          left: -190 + blob2X,
          width: 660,
          height: 660,
          borderRadius: '50%',
          transform: `scale(${blob2Scale})`,
          background: isLight
            ? 'radial-gradient(circle, rgba(132, 224, 36, 0.48) 0%, rgba(132, 224, 36, 0.16) 48%, rgba(132, 224, 36, 0) 72%)'
            : 'radial-gradient(circle, rgba(102, 204, 51, 0.28) 0%, rgba(15, 78, 32, 0.26) 50%, rgba(4, 28, 13, 0) 74%)',
          filter: 'blur(48px)',
          pointerEvents: 'none',
        }}
      />

      {/* Floating ambient bokeh particles */}
      {PARTICLES.map((p, idx) => {
        const yOffset = (p.y - t * p.speed + 1280) % 1280;
        const xWobble = Math.sin(t * 1.8 + p.phase) * 14;
        const opacity = interpolate(Math.sin(t * 2.2 + p.phase), [-1, 1], [0.18, 0.65]);
        return (
          <div
            key={idx}
            style={{
              position: 'absolute',
              left: p.x + xWobble,
              top: yOffset,
              width: p.size,
              height: p.size,
              borderRadius: '50%',
              backgroundColor: isLight ? COLORS.limePrimary : COLORS.limeBright,
              opacity,
              boxShadow: `0 0 ${p.size * 3}px ${COLORS.limeGlow}`,
              pointerEvents: 'none',
            }}
          />
        );
      })}

      {/* Center subtle vignette for dark mode */}
      {!isLight && (
        <div
          style={{
            position: 'absolute',
            inset: 0,
            background:
              'radial-gradient(circle at 50% 45%, rgba(16, 75, 34, 0.22) 0%, rgba(2, 18, 8, 0.75) 100%)',
            pointerEvents: 'none',
          }}
        />
      )}

      {children}
    </AbsoluteFill>
  );
};
