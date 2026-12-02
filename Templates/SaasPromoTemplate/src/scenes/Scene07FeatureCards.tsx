import React from 'react';
import { AbsoluteFill, Easing, interpolate, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY } from '../theme';
import { Search, Gauge, KeyRound, Link2, CheckCircle2 } from 'lucide-react';

type SceneProps = {
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene07FeatureCards: React.FC<SceneProps> = ({ sceneId, params = {}, offsets }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const cards = [
    {
      title: (params.card1Title as string) || 'Rank #1 on Google',
      subtitle: 'SERP Position Tracker',
      Icon: Search,
      metric: (params.card1Metric as string) || '#1 Position',
      detail: '148 High-Intent Keywords in Top 3',
      badge: '+284% Clicks',
      bars: [35, 52, 68, 84, 100],
    },
    {
      title: (params.card2Title as string) || 'Technical SEO',
      subtitle: 'Core Web Vitals',
      Icon: Gauge,
      metric: (params.card2Metric as string) || '99 / 100',
      detail: 'Zero Crawl Errors • 0.4s LCP Speed',
      badge: 'Site Healthy',
      bars: [92, 95, 97, 99, 100],
    },
    {
      title: (params.card3Title as string) || 'Buyer Keywords',
      subtitle: 'Revenue-First Strategy',
      Icon: KeyRound,
      metric: (params.card3Metric as string) || '42.5K / mo',
      detail: 'Targeting High-Converting Search Intent',
      badge: 'Low KD',
      bars: [42, 60, 74, 88, 96],
    },
    {
      title: (params.card4Title as string) || 'Authority Links',
      subtitle: 'White-Hat PR Outreach',
      Icon: Link2,
      metric: (params.card4Metric as string) || 'DR 74+',
      detail: '38 Editorial Backlinks Built Monthly',
      badge: 'Verified',
      bars: [28, 48, 66, 82, 95],
    },
  ];

  const activeFloat = interpolate(t, [0.6, 9.2], [0, 3], {
    easing: Easing.inOut(Easing.cubic),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const activeIndex = Math.round(activeFloat);
  const camZoom = interpolate(Math.sin(t * 1.4), [-1, 1], [0.98, 1.03]);

  return (
    <AmbientBackground variant="dark">
      <AbsoluteFill
        style={{
          fontFamily: FONT_FAMILY,
          justifyContent: 'center',
          alignItems: 'center',
          transform: `scale(${camZoom})`,
        }}
      >
        <DraggableElement
          sceneId={sceneId}
          elementId="header"
          offsets={offsets}
          style={{ position: 'absolute', top: 185, width: '100%', textAlign: 'center', padding: '0 40px' }}
        >
          <div style={{ fontSize: 48, fontWeight: 800, color: COLORS.textLight, letterSpacing: '-0.03em' }}>
            {cards[activeIndex].title}
          </div>
          <div style={{ fontSize: 22, fontWeight: 600, color: COLORS.limeBright, marginTop: 6 }}>
            {cards[activeIndex].subtitle}
          </div>
        </DraggableElement>

        <DraggableElement sceneId={sceneId} elementId="carousel" offsets={offsets}>
          <div style={{ position: 'relative', width: 720, height: 480, marginTop: 110, perspective: 1200 }}>
            {cards.map((card, idx) => {
              const offset = idx - activeFloat;
              const translateX = offset * 560;
              const scale = interpolate(Math.abs(offset), [0, 1], [1, 0.82], { extrapolateRight: 'clamp' });
              const rotateY = interpolate(offset, [-1, 0, 1], [20, 0, -20], {
                extrapolateLeft: 'clamp',
                extrapolateRight: 'clamp',
              });
              const opacity = interpolate(Math.abs(offset), [0, 1.3], [1, 0.22], { extrapolateRight: 'clamp' });
              const Icon = card.Icon;

              return (
                <div
                  key={idx}
                  style={{
                    position: 'absolute',
                    left: 80,
                    top: 16,
                    width: 560,
                    height: 390,
                    backgroundColor: '#FFFFFF',
                    borderRadius: 28,
                    padding: 32,
                    boxShadow: '0 34px 80px rgba(0, 0, 0, 0.5)',
                    transform: `translateX(${translateX}px) scale(${scale}) rotateY(${rotateY}deg)`,
                    opacity,
                    display: 'flex',
                    flexDirection: 'column',
                    justifyContent: 'space-between',
                  }}
                >
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <div
                      style={{
                        width: 58,
                        height: 58,
                        borderRadius: 16,
                        backgroundColor: COLORS.limeSoft,
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                      }}
                    >
                      <Icon size={30} color="#2E6B05" />
                    </div>
                    <div
                      style={{
                        backgroundColor: COLORS.limePrimary,
                        color: '#062311',
                        padding: '8px 16px',
                        borderRadius: 999,
                        fontSize: 15,
                        fontWeight: 800,
                      }}
                    >
                      {card.badge}
                    </div>
                  </div>

                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-end' }}>
                    <div>
                      <div style={{ fontSize: 52, fontWeight: 800, color: COLORS.textDark, letterSpacing: '-0.03em' }}>
                        {card.metric}
                      </div>
                      <div style={{ fontSize: 19, fontWeight: 600, color: COLORS.textMutedDark, marginTop: 6, maxWidth: 320 }}>
                        {card.detail}
                      </div>
                    </div>

                    <div style={{ display: 'flex', alignItems: 'flex-end', gap: 6, height: 68 }}>
                      {card.bars.map((b, bIdx) => (
                        <div
                          key={bIdx}
                          style={{
                            width: 14,
                            height: `${b * 0.65}%`,
                            borderRadius: 4,
                            backgroundColor: bIdx === 4 ? COLORS.limePrimary : 'rgba(140, 230, 46, 0.35)',
                          }}
                        />
                      ))}
                    </div>
                  </div>

                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      gap: 8,
                      paddingTop: 14,
                      borderTop: '1px solid rgba(17,24,28,0.08)',
                      fontSize: 15,
                      fontWeight: 700,
                      color: '#2E6B05',
                    }}
                  >
                    <CheckCircle2 size={18} /> Automated Weekly Reporting Included
                  </div>
                </div>
              );
            })}
          </div>
        </DraggableElement>
      </AbsoluteFill>
    </AmbientBackground>
  );
};
