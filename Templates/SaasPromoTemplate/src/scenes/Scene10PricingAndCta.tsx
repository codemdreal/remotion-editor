import React from 'react';
import { AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { SeoDashboardMockup } from '../components/SeoDashboardMockup';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';
import { ShieldCheck, Infinity as InfinityIcon, TrendingUp, ArrowRight, MousePointer2 } from 'lucide-react';
import { SeoPromoProps } from '../types';

type Scene10Props = SeoPromoProps & {
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene10PricingAndCta: React.FC<Scene10Props> = ({
  brandName,
  websiteUrl,
  ctaText,
  headlineTag,
  sceneId,
  params = {},
  offsets,
}) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const pricingBadge = (params.pricingBadge as string) || 'Transparent Pricing';
  const roiTop = (params.roiTop as string) || 'Compounding';
  const roiHighlight = (params.roiHighlight as string) || '3x Organic ROI';
  const finePrint = (params.finePrint as string) || 'Custom SEO roadmap delivered in 48 hours. No obligation.';

  const phase = t < 1.8 ? 'A' : t < 4.2 ? 'B' : 'C';

  const cardPop = spring({ frame: Math.max(0, frame - 0.15 * fps), fps, config: SPRINGS.bouncy });
  const phaseBIn = spring({ frame: Math.max(0, frame - 1.8 * fps), fps, config: SPRINGS.bouncy });
  const ctaIn = spring({ frame: Math.max(0, frame - 4.2 * fps), fps, config: SPRINGS.snappy });

  const buttonPulse = 1 + Math.sin(t * 5) * 0.035;
  const shimmerX = interpolate((t - 4.2) % 2.2, [0, 1.2], [-160, 420], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const cursorEnter = interpolate(t, [6.4, 7.2], [180, 0], {
    easing: Easing.out(Easing.cubic),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const clickRipple = interpolate(t, [7.25, 7.95], [0, 1], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  if (phase === 'A') {
    return (
      <AmbientBackground variant="dark">
        <AbsoluteFill style={{ justifyContent: 'center', alignItems: 'center', fontFamily: FONT_FAMILY, padding: '0 48px', textAlign: 'center' }}>
          <DraggableElement sceneId={sceneId} elementId="pricingCard" offsets={offsets}>
            <div
              style={{
                width: 330,
                height: 330,
                borderRadius: 48,
                backgroundColor: '#FFFFFF',
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 16,
                transform: `scale(${cardPop})`,
                boxShadow: '0 32px 84px rgba(0,0,0,0.5)',
              }}
            >
              <div
                style={{
                  width: 112,
                  height: 112,
                  borderRadius: '50%',
                  backgroundColor: COLORS.limeSoft,
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                }}
              >
                <ShieldCheck size={60} color="#2E6B05" />
              </div>
              <span style={{ fontSize: 24, fontWeight: 800, color: COLORS.textDark }}>
                {pricingBadge}
              </span>
            </div>
          </DraggableElement>
        </AbsoluteFill>
      </AmbientBackground>
    );
  }

  if (phase === 'B') {
    return (
      <AmbientBackground variant="light">
        <AbsoluteFill
          style={{
            justifyContent: 'center',
            alignItems: 'center',
            fontFamily: FONT_FAMILY,
            transform: `scale(${phaseBIn})`,
            opacity: phaseBIn,
            textAlign: 'center',
          }}
        >
          <DraggableElement sceneId={sceneId} elementId="roiBlock" offsets={offsets}>
            <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center' }}>
              <InfinityIcon size={92} color={COLORS.limePrimary} strokeWidth={2.5} />
              <div style={{ fontSize: 58, fontWeight: 800, color: COLORS.textDark, letterSpacing: '-0.03em', marginTop: 12 }}>
                {roiTop}
              </div>
              <div style={{ fontSize: 64, fontWeight: 800, color: '#2E6B05', letterSpacing: '-0.03em' }}>
                {roiHighlight}
              </div>
            </div>
          </DraggableElement>
        </AbsoluteFill>
      </AmbientBackground>
    );
  }

  return (
    <AmbientBackground variant="light">
      <AbsoluteFill
        style={{
          justifyContent: 'center',
          alignItems: 'center',
          fontFamily: FONT_FAMILY,
          padding: '64px 36px',
          opacity: ctaIn,
          transform: `translateY(${interpolate(ctaIn, [0, 1], [34, 0])}px)`,
        }}
      >
        <DraggableElement sceneId={sceneId} elementId="brandHeader" offsets={offsets}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 12, marginBottom: 24 }}>
            <div
              style={{
                width: 44,
                height: 44,
                borderRadius: 12,
                backgroundColor: COLORS.limePrimary,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              <TrendingUp size={26} color="#062311" strokeWidth={3} />
            </div>
            <span style={{ fontSize: 34, fontWeight: 800, color: COLORS.textDark, letterSpacing: '-0.03em' }}>
              {brandName}
            </span>
          </div>
        </DraggableElement>

        <DraggableElement sceneId={sceneId} elementId="ctaHeadline" offsets={offsets}>
          <div
            style={{
              fontSize: 54,
              fontWeight: 800,
              color: COLORS.textDark,
              letterSpacing: '-0.03em',
              textAlign: 'center',
              lineHeight: 1.12,
              marginBottom: 28,
            }}
          >
            {headlineTag}
          </div>
        </DraggableElement>

        <DraggableElement sceneId={sceneId} elementId="ctaDashboard" offsets={offsets}>
          <div
            style={{
              transform: `perspective(1200px) rotateX(4deg) scale(0.76)`,
              transformOrigin: 'center center',
              marginTop: -40,
              marginBottom: -30,
            }}
          >
            <SeoDashboardMockup brandName={brandName} mode="dark" animateChart={false} />
          </div>
        </DraggableElement>

        <DraggableElement sceneId={sceneId} elementId="ctaUrl" offsets={offsets}>
          <div style={{ fontSize: 26, fontWeight: 600, color: COLORS.textDark, marginTop: 18, marginBottom: 20 }}>
            {websiteUrl}
          </div>
        </DraggableElement>

        <DraggableElement sceneId={sceneId} elementId="ctaButton" offsets={offsets}>
          <div style={{ position: 'relative', display: 'inline-flex', alignItems: 'center', justifyContent: 'center' }}>
            {clickRipple > 0 && clickRipple < 1 && (
              <div
                style={{
                  position: 'absolute',
                  inset: -12,
                  borderRadius: 28,
                  border: '3px solid #2E6B05',
                  transform: `scale(${1 + clickRipple * 0.35})`,
                  opacity: 1 - clickRipple,
                  pointerEvents: 'none',
                }}
              />
            )}

            <div
              style={{
                position: 'relative',
                overflow: 'hidden',
                backgroundColor: COLORS.limePrimary,
                color: '#062311',
                padding: '18px 42px',
                borderRadius: 20,
                fontSize: 28,
                fontWeight: 800,
                display: 'inline-flex',
                alignItems: 'center',
                gap: 12,
                transform: `scale(${buttonPulse})`,
                boxShadow: `0 18px 44px ${COLORS.limeGlow}`,
                border: '2px solid rgba(6, 35, 17, 0.16)',
              }}
            >
              <div
                style={{
                  position: 'absolute',
                  top: 0,
                  bottom: 0,
                  left: shimmerX,
                  width: 70,
                  background: 'linear-gradient(90deg, transparent, rgba(255,255,255,0.55), transparent)',
                  transform: 'skewX(-20deg)',
                  pointerEvents: 'none',
                }}
              />
              {ctaText}
              <ArrowRight size={26} strokeWidth={3} />
            </div>

            {t >= 6.4 && (
              <div
                style={{
                  position: 'absolute',
                  right: -18 - cursorEnter,
                  bottom: -24 - cursorEnter * 0.6,
                  opacity: interpolate(t, [6.4, 6.7], [0, 1], { extrapolateRight: 'clamp' }),
                  filter: 'drop-shadow(0 8px 14px rgba(0,0,0,0.3))',
                  pointerEvents: 'none',
                }}
              >
                <MousePointer2 size={40} color="#11181C" fill="#FFFFFF" />
              </div>
            )}
          </div>
        </DraggableElement>

        <DraggableElement sceneId={sceneId} elementId="finePrint" offsets={offsets}>
          <div style={{ fontSize: 15, fontWeight: 500, color: COLORS.textMutedDark, marginTop: 22, textAlign: 'center' }}>
            {finePrint}
          </div>
        </DraggableElement>
      </AbsoluteFill>
    </AmbientBackground>
  );
};
