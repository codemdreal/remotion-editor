import React from 'react';
import { Easing, interpolate, useCurrentFrame, useVideoConfig } from 'remotion';
import { COLORS } from '../theme';

type GlowingSwoopProps = {
  path: string;
  color?: string;
  strokeWidth?: number;
  startSec?: number;
  durationSec?: number;
  width?: number;
  height?: number;
  style?: React.CSSProperties;
};

export const GlowingSwoop: React.FC<GlowingSwoopProps> = ({
  path,
  color = COLORS.limeBright,
  strokeWidth = 10,
  startSec = 0,
  durationSec = 1.1,
  width = 720,
  height = 1280,
  style,
}) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();

  const startFrame = startSec * fps;
  const endFrame = (startSec + durationSec) * fps;
  const pathLength = 1200;

  const progress = interpolate(frame, [startFrame, endFrame], [0, 1], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
    easing: Easing.inOut(Easing.cubic),
  });

  const dashOffset = interpolate(progress, [0, 0.65, 1], [pathLength, 0, -pathLength * 0.85]);
  const opacity = interpolate(progress, [0, 0.1, 0.85, 1], [0, 1, 1, 0]);

  return (
    <svg
      width={width}
      height={height}
      viewBox={`0 0 ${width} ${height}`}
      style={{
        position: 'absolute',
        inset: 0,
        pointerEvents: 'none',
        opacity,
        ...style,
      }}
    >
      <defs>
        <filter id="swoopGlow" x="-30%" y="-30%" width="160%" height="160%">
          <feGaussianBlur stdDeviation="8" result="blur" />
          <feMerge>
            <feMergeNode in="blur" />
            <feMergeNode in="SourceGraphic" />
          </feMerge>
        </filter>
      </defs>
      <path
        d={path}
        fill="none"
        stroke={color}
        strokeWidth={strokeWidth}
        strokeLinecap="round"
        strokeDasharray={`${pathLength * 0.25} ${pathLength}`}
        strokeDashoffset={dashOffset}
        filter="url(#swoopGlow)"
      />
    </svg>
  );
};
