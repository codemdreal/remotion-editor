import React from 'react';
import { AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { SeoDashboardMockup } from '../components/SeoDashboardMockup';
import { GlowingSwoop } from '../components/GlowingSwoop';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';
import { Sparkles, TrendingUp } from 'lucide-react';

type Scene05MeetBrandProps = {
  brandName: string;
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene05MeetBrand: React.FC<Scene05MeetBrandProps> = ({
  brandName,
  sceneId,
  params = {},
  offsets,
}) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const badge = (params.badge as string) || 'AI-Powered';
  const callout = (params.callout as string) || 'Done-For-You SEO Growth Engine';

  const titleIn = spring({ frame, fps, config: SPRINGS.bouncy });
  const titleOut = interpolate(t, [1.05, 1.45], [1, 0], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const dashSlide = interpolate(t, [1.15, 2.05], [-880, -335], {
    easing: Easing.out(Easing.cubic),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const dashRotateY = interpolate(t, [1.15, 2.1], [16, 4], {
    easing: Easing.out(Easing.cubic),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const calloutIn = spring({
    frame: Math.max(0, frame - 1.9 * fps),
    fps,
    config: SPRINGS.snappy,
  });

  return (
    <AmbientBackground variant="light">
      <GlowingSwoop
        path="M 760 220 Q 520 340 580 540 T 460 880"
        color={COLORS.limePrimary}
        strokeWidth={12}
        startSec={1.5}
        durationSec={1.3}
      />

      <AbsoluteFill
        style={{
          justifyContent: 'center',
          alignItems: 'center',
          fontFamily: FONT_FAMILY,
          opacity: titleIn * titleOut,
          transform: `scale(${interpolate(titleIn, [0, 1], [0.85, 1])})`,
        }}
      >
        <DraggableElement sceneId={sceneId} elementId="meetLogo" offsets={offsets}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 16 }}>
            <div
              style={{
                width: 72,
                height: 72,
                borderRadius: 20,
                backgroundColor: COLORS.limePrimary,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                boxShadow: `0 16px 40px ${COLORS.limeGlow}`,
              }}
            >
              <TrendingUp size={40} color="#062311" strokeWidth={3} />
            </div>
            <div>
              <div style={{ fontSize: 22, fontWeight: 700, color: COLORS.textMutedDark }}>Meet</div>
              <div
                style={{
                  fontSize: 62,
                  fontWeight: 800,
                  color: COLORS.textDark,
                  letterSpacing: '-0.03em',
                  lineHeight: 1,
                }}
              >
                {brandName}
              </div>
            </div>
          </div>
        </DraggableElement>
      </AbsoluteFill>

      {t >= 1.1 && (
        <AbsoluteFill style={{ justifyContent: 'center', fontFamily: FONT_FAMILY }}>
          <DraggableElement
            sceneId={sceneId}
            elementId="dashboard"
            offsets={offsets}
            style={{ position: 'absolute', left: dashSlide, top: 390 }}
          >
            <div
              style={{
                transform: `perspective(1200px) rotateY(${dashRotateY}deg) scale(0.88)`,
                transformOrigin: 'left center',
              }}
            >
              <SeoDashboardMockup brandName={brandName} mode="dark" />
            </div>
          </DraggableElement>

          <DraggableElement
            sceneId={sceneId}
            elementId="callout"
            offsets={offsets}
            style={{ position: 'absolute', right: 34, top: 515, width: 248 }}
          >
            <div
              style={{
                opacity: calloutIn,
                transform: `translateY(${interpolate(calloutIn, [0, 1], [28, 0])}px)`,
              }}
            >
              <div
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  backgroundColor: COLORS.limeSoft,
                  color: '#2E6B05',
                  padding: '6px 12px',
                  borderRadius: 999,
                  fontSize: 13,
                  fontWeight: 800,
                  marginBottom: 12,
                }}
              >
                <Sparkles size={14} /> {badge}
              </div>
              <div
                style={{
                  fontSize: 36,
                  fontWeight: 800,
                  color: COLORS.textDark,
                  lineHeight: 1.12,
                  letterSpacing: '-0.03em',
                }}
              >
                {callout}
              </div>
            </div>
          </DraggableElement>
        </AbsoluteFill>
      )}
    </AmbientBackground>
  );
};
