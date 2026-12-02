import React from 'react';
import { AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { GlowingSwoop } from '../components/GlowingSwoop';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';
import { Search } from 'lucide-react';

type SceneProps = {
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene01Hook: React.FC<SceneProps> = ({ sceneId, params = {}, offsets }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const prefix = (params.prefix as string) || 'Are You a';
  const roles = Array.isArray(params.roles) && params.roles.length >= 3
    ? (params.roles as string[])
    : ['SaaS Founder', 'E-Commerce', 'Local Brand'];
  const suffix = (params.suffix as string) || 'who is...';
  const searchQuery = (params.searchQuery as string) || 'best seo agency near me';

  const enter = spring({ frame, fps, config: SPRINGS.snappy });
  const slideUp = interpolate(enter, [0, 1], [18, 0]);
  const textOpacity = interpolate(frame, [0, 8], [0.9, 1], { extrapolateRight: 'clamp' });
  const camScale = interpolate(t, [0, 4.5], [1, 1.05], { extrapolateRight: 'clamp' });

  const roleIndex = t < 1.45 ? 0 : t < 2.65 ? 1 : 2;
  const currentRole = roles[roleIndex] ?? roles[0];

  const roleStart = roleIndex === 0 ? 0.35 : roleIndex === 1 ? 1.45 : 2.65;
  const rolePop = spring({
    frame: Math.max(0, frame - roleStart * fps),
    fps,
    config: SPRINGS.bouncy,
  });
  const boxScale = interpolate(rolePop, [0, 1], [0.82, 1]);
  const cursorOpacity = Math.sin(t * 14) > 0 ? 1 : 0.25;

  const searchPop = spring({
    frame: Math.max(0, frame - 0.55 * fps),
    fps,
    config: SPRINGS.snappy,
  });
  const typedText = searchQuery.slice(
    0,
    Math.floor(interpolate(t, [0.7, 2.4], [0, searchQuery.length], { extrapolateLeft: 'clamp', extrapolateRight: 'clamp' }))
  );

  return (
    <AmbientBackground variant="light">
      <GlowingSwoop
        path="M -60 880 Q 180 650 380 760 T 790 420"
        color={COLORS.limePrimary}
        strokeWidth={14}
        startSec={0.1}
        durationSec={1.25}
      />
      <GlowingSwoop
        path="M 100 1120 Q 320 920 520 980 T 760 720"
        color={COLORS.limeBright}
        strokeWidth={9}
        startSec={1.15}
        durationSec={1.2}
      />

      <AbsoluteFill
        style={{
          justifyContent: 'center',
          alignItems: 'center',
          padding: '0 44px',
          fontFamily: FONT_FAMILY,
          transform: `translateY(${slideUp}px) scale(${camScale})`,
          opacity: textOpacity,
        }}
      >
        <div
          style={{
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'center',
            gap: 20,
            textAlign: 'center',
          }}
        >
          <DraggableElement sceneId={sceneId} elementId="prefix" offsets={offsets}>
            <span
              style={{
                fontSize: 48,
                fontWeight: 700,
                color: COLORS.textDark,
                letterSpacing: '-0.03em',
              }}
            >
              {prefix}
            </span>
          </DraggableElement>

          <DraggableElement sceneId={sceneId} elementId="rolePill" offsets={offsets}>
            <div
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 8,
                transform: `scale(${boxScale})`,
              }}
            >
              <div
                style={{
                  backgroundColor: COLORS.limePrimary,
                  padding: '14px 28px',
                  borderRadius: 14,
                  boxShadow: `0 14px 36px ${COLORS.limeGlow}`,
                  border: '2px solid rgba(6, 35, 17, 0.12)',
                }}
              >
                <span
                  style={{
                    fontSize: 52,
                    fontWeight: 800,
                    color: '#09220A',
                    letterSpacing: '-0.03em',
                    whiteSpace: 'nowrap',
                  }}
                >
                  {currentRole}
                </span>
              </div>
              <div
                style={{
                  width: 5,
                  height: 66,
                  borderRadius: 4,
                  backgroundColor: '#2E6B05',
                  opacity: cursorOpacity,
                }}
              />
            </div>
          </DraggableElement>

          <DraggableElement sceneId={sceneId} elementId="suffix" offsets={offsets}>
            <span
              style={{
                fontSize: 44,
                fontWeight: 700,
                color: COLORS.textDark,
                letterSpacing: '-0.02em',
                opacity: interpolate(t, [0.35, 0.75], [0, 1], {
                  extrapolateLeft: 'clamp',
                  extrapolateRight: 'clamp',
                }),
              }}
            >
              {suffix}
            </span>
          </DraggableElement>

          <DraggableElement sceneId={sceneId} elementId="searchBar" offsets={offsets}>
            <div
              style={{
                marginTop: 28,
                width: 500,
                backgroundColor: '#FFFFFF',
                border: '1.5px solid rgba(17, 24, 28, 0.1)',
                borderRadius: 999,
                padding: '14px 22px',
                display: 'flex',
                alignItems: 'center',
                gap: 12,
                boxShadow: '0 16px 38px rgba(17, 24, 28, 0.08)',
                transform: `scale(${searchPop}) translateY(${Math.sin(t * 2.5) * 4}px)`,
                opacity: searchPop,
              }}
            >
              <Search size={22} color="#2E6B05" strokeWidth={2.5} />
              <span style={{ fontSize: 19, fontWeight: 600, color: COLORS.textDark }}>
                {typedText}
                <span style={{ opacity: cursorOpacity, color: '#2E6B05' }}>|</span>
              </span>
            </div>
          </DraggableElement>
        </div>
      </AbsoluteFill>
    </AmbientBackground>
  );
};
