import React from 'react';
import { AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { SeoDashboardMockup } from '../components/SeoDashboardMockup';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';

const PILLS = [
  { id: 'pill1', label: 'Technical Audit', x: 55, y: 185, delay: 1.5 },
  { id: 'pill2', label: 'AI Overviews', x: 430, y: 170, delay: 1.62 },
  { id: 'pill3', label: 'Link Building', x: 48, y: 270, delay: 1.74 },
  { id: 'pill4', label: 'Local SEO', x: 470, y: 265, delay: 1.86 },
  { id: 'pill5', label: 'Content Clusters', x: 65, y: 980, delay: 1.98 },
  { id: 'pill6', label: 'Live ROI', x: 465, y: 960, delay: 2.1 },
];

type SceneProps = {
  brandName: string;
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene08WorkspaceFlip: React.FC<SceneProps> = ({ brandName, sceneId, params = {}, offsets }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const topLabel = (params.topLabel as string) || 'All in one proven';
  const bottomHeadline = (params.bottomHeadline as string) || 'SEO Growth System';

  const flipDeg = interpolate(t, [1.45, 1.95], [0, 180], {
    easing: Easing.inOut(Easing.cubic),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const isDarkCard = flipDeg >= 90;
  const visualRotateY = isDarkCard ? flipDeg - 180 : flipDeg;

  const headlineIn = spring({ frame, fps, config: SPRINGS.snappy });

  return (
    <AmbientBackground variant="light">
      <AbsoluteFill style={{ justifyContent: 'center', alignItems: 'center', fontFamily: FONT_FAMILY }}>
        <DraggableElement
          sceneId={sceneId}
          elementId="topLabel"
          offsets={offsets}
          style={{ position: 'absolute', top: 330, textAlign: 'center', opacity: headlineIn }}
        >
          <span style={{ fontSize: 34, fontWeight: 700, color: COLORS.textMutedDark }}>
            {topLabel}
          </span>
        </DraggableElement>

        <DraggableElement sceneId={sceneId} elementId="dashboard" offsets={offsets}>
          <div style={{ transform: `perspective(1400px) rotateY(${visualRotateY}deg) scale(0.78)`, marginTop: 40 }}>
            <SeoDashboardMockup brandName={brandName} mode={isDarkCard ? 'dark' : 'light'} animateChart={false} />
          </div>
        </DraggableElement>

        <DraggableElement
          sceneId={sceneId}
          elementId="bottomHeadline"
          offsets={offsets}
          style={{ position: 'absolute', bottom: 310, textAlign: 'center', opacity: headlineIn }}
        >
          <span style={{ fontSize: 52, fontWeight: 800, color: COLORS.textDark, letterSpacing: '-0.03em' }}>
            {bottomHeadline}
          </span>
        </DraggableElement>

        {PILLS.map((pill, idx) => {
          const pop = spring({
            frame: Math.max(0, frame - pill.delay * fps),
            fps,
            config: SPRINGS.bouncy,
          });
          const floatY = Math.sin(t * 2.8 + idx) * 7;
          return (
            <DraggableElement
              key={pill.id}
              sceneId={sceneId}
              elementId={pill.id}
              offsets={offsets}
              style={{ position: 'absolute', left: pill.x, top: pill.y + floatY }}
            >
              <div
                style={{
                  transform: `scale(${pop})`,
                  opacity: pop,
                  backgroundColor: COLORS.limePrimary,
                  color: '#062311',
                  padding: '10px 20px',
                  borderRadius: 12,
                  fontSize: 18,
                  fontWeight: 800,
                  boxShadow: `0 12px 28px ${COLORS.limeGlow}`,
                }}
              >
                {pill.label}
              </div>
            </DraggableElement>
          );
        })}
      </AbsoluteFill>
    </AmbientBackground>
  );
};
