import React from 'react';
import { AbsoluteFill, interpolate, useCurrentFrame, useVideoConfig } from 'remotion';
import { COLORS } from '../theme';

type AmbientBackgroundProps = {
  variant?: 'light' | 'dark';
  children?: React.ReactNode;
};

export const AmbientBackground: React.FC<AmbientBackgroundProps> = ({ variant = 'dark', children }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const isLight = variant === 'light';
  const bgColor = isLight ? COLORS.lightBg : COLORS.darkBg;
  const shift = interpolate(Math.sin(t * 0.7), [-1, 1], [-50, 50]);

  return (
    <AbsoluteFill style={{ backgroundColor: bgColor, overflow: 'hidden' }}>
      <div
        style={{
          position: 'absolute',
          top: -180 + shift,
          right: -180,
          width: 600,
          height: 600,
          borderRadius: '50%',
          background: isLight
            ? 'radial-gradient(circle, rgba(59, 130, 246, 0.16) 0%, rgba(59, 130, 246, 0) 70%)'
            : 'radial-gradient(circle, rgba(59, 130, 246, 0.2) 0%, rgba(9, 13, 20, 0) 72%)',
          filter: 'blur(42px)',
          pointerEvents: 'none',
        }}
      />
      {children}
    </AbsoluteFill>
  );
};
