import React from 'react';
import { AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';

const EMOJIS = [
  { id: 'emoji1', char: '🚀', x: 95, y: 240, delay: 0.15 },
  { id: 'emoji2', char: '🔥', x: 560, y: 290, delay: 0.3 },
  { id: 'emoji3', char: '📈', x: 120, y: 920, delay: 0.45 },
  { id: 'emoji4', char: '🎯', x: 540, y: 880, delay: 0.6 },
];

type SceneProps = {
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene09BestPart: React.FC<SceneProps> = ({ sceneId, params = {}, offsets }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const intro = (params.intro as string) || 'The Best Part?';
  const offerBadge = (params.offerBadge as string) || '100% FREE';
  const offerSub = (params.offerSub as string) || 'SEO Growth Audit';
  const outroTop = (params.outroTop as string) || 'Zero Long-Term';
  const outroHighlight = (params.outroHighlight as string) || 'Contract Lock-In';

  const stage = t < 1.25 ? 0 : t < 4.3 ? 1 : 2;
  const stageStart = stage === 0 ? 0 : stage === 1 ? 1.25 : 4.3;

  const pop = spring({
    frame: Math.max(0, frame - stageStart * fps),
    fps,
    config: SPRINGS.bouncy,
  });
  const slamScale = interpolate(pop, [0, 1], [1.22, 1]);

  return (
    <AmbientBackground variant="light">
      {EMOJIS.map((em, idx) => {
        const s = spring({
          frame: Math.max(0, frame - em.delay * fps),
          fps,
          config: SPRINGS.bouncy,
        });
        const floatY = Math.sin(t * 3.2 + idx * 1.5) * 16;
        const rot = Math.sin(t * 2.4 + idx) * 10;
        return (
          <DraggableElement
            key={em.id}
            sceneId={sceneId}
            elementId={em.id}
            offsets={offsets}
            style={{ position: 'absolute', left: em.x, top: em.y + floatY }}
          >
            <div
              style={{
                fontSize: 58,
                transform: `scale(${s}) rotate(${rot}deg)`,
                opacity: s,
                filter: 'drop-shadow(0 12px 18px rgba(0,0,0,0.12))',
              }}
            >
              {em.char}
            </div>
          </DraggableElement>
        );
      })}

      <AbsoluteFill
        style={{
          justifyContent: 'center',
          alignItems: 'center',
          fontFamily: FONT_FAMILY,
          padding: '0 44px',
          textAlign: 'center',
        }}
      >
        <DraggableElement sceneId={sceneId} elementId="centerOffer" offsets={offsets}>
          <div style={{ transform: `scale(${slamScale})`, opacity: pop }}>
            {stage === 0 && (
              <div style={{ fontSize: 58, fontWeight: 800, color: COLORS.textDark, letterSpacing: '-0.03em' }}>
                {intro}
              </div>
            )}

            {stage === 1 && (
              <div>
                <div style={{ fontSize: 36, fontWeight: 700, color: COLORS.textMutedDark }}>
                  Start with a
                </div>
                <div
                  style={{
                    display: 'inline-block',
                    backgroundColor: COLORS.limePrimary,
                    padding: '8px 26px',
                    borderRadius: 16,
                    margin: '12px 0',
                    boxShadow: `0 14px 36px ${COLORS.limeGlow}`,
                  }}
                >
                  <span style={{ fontSize: 64, fontWeight: 800, color: '#062311', letterSpacing: '-0.03em' }}>
                    {offerBadge}
                  </span>
                </div>
                <div style={{ fontSize: 42, fontWeight: 800, color: COLORS.textDark }}>
                  {offerSub}
                </div>
              </div>
            )}

            {stage === 2 && (
              <div>
                <div style={{ fontSize: 54, fontWeight: 800, color: COLORS.textDark, lineHeight: 1.15, letterSpacing: '-0.03em' }}>
                  {outroTop}
                </div>
                <div style={{ fontSize: 58, fontWeight: 800, color: '#2E6B05', lineHeight: 1.15, letterSpacing: '-0.03em' }}>
                  {outroHighlight}
                </div>
              </div>
            )}
          </div>
        </DraggableElement>
      </AbsoluteFill>
    </AmbientBackground>
  );
};
