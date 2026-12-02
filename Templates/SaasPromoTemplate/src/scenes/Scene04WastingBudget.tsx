import React from 'react';
import { AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';
import { MousePointer2 } from 'lucide-react';

const SAND_GRAINS = Array.from({ length: 42 }, (_, i) => ({
  id: i,
  x: 60 + ((i * 137) % 600),
  baseY: 1020 + ((i * 53) % 210),
  size: 8 + (i % 3) * 4,
  speed: 140 + (i % 5) * 45,
  delay: (i % 10) * 0.14,
}));

type SceneProps = {
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene04WastingBudget: React.FC<SceneProps> = ({ sceneId, params = {}, offsets }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const prefix = (params.prefix as string) || 'Wasting budget on';
  const words = Array.isArray(params.words) && params.words.length >= 3
    ? (params.words as string[])
    : ['Paid Ads', 'Broken Links', 'Dead Content'];
  const q1 = (params.questionLine1 as string) || 'Where are my';
  const q2 = (params.questionHighlight as string) || 'Organic Leads?';

  const showQuestion = t >= 2.85;
  const wordIdx = t < 1.1 ? 0 : t < 2.0 ? 1 : 2;
  const wordStart = wordIdx === 0 ? 0 : wordIdx === 1 ? 1.1 : 2.0;
  const wordPop = spring({
    frame: Math.max(0, frame - wordStart * fps),
    fps,
    config: SPRINGS.snappy,
  });

  const qEnter = spring({
    frame: Math.max(0, frame - 2.85 * fps),
    fps,
    config: SPRINGS.bouncy,
  });

  const cursorX = interpolate(t, [0.15, 2.6], [140, 540], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const cursorY = 980 + Math.sin(t * 8) * 22;

  const flyY = interpolate(t, [2.2, 3.3], [920, -160], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  return (
    <AmbientBackground variant="dark">
      <svg
        width="720"
        height="1280"
        viewBox="0 0 720 1280"
        style={{
          position: 'absolute',
          inset: 0,
          opacity: showQuestion ? 0.08 : 0.25,
          pointerEvents: 'none',
        }}
      >
        <path
          d="M 80 80 L 640 80 C 640 420 410 560 410 640 C 410 720 640 860 640 1200 L 80 1200 C 80 860 310 720 310 640 C 310 560 80 420 80 80 Z"
          fill="rgba(140, 230, 46, 0.2)"
          stroke="rgba(140, 230, 46, 0.4)"
          strokeWidth="4"
        />
      </svg>

      {!showQuestion && (
        <>
          <div
            style={{
              position: 'absolute',
              bottom: -140,
              left: -60,
              right: -60,
              height: 390,
              borderRadius: '50% 50% 0 0',
              background:
                'radial-gradient(ellipse at top, rgba(163, 247, 69, 0.78) 0%, rgba(140, 230, 46, 0.35) 50%, rgba(4, 28, 13, 0) 82%)',
              filter: 'blur(14px)',
            }}
          />
          {SAND_GRAINS.map((g) => {
            const dropY = 640 + (((t + g.delay) * g.speed) % (g.baseY - 640));
            const spreadX = interpolate(dropY, [640, g.baseY], [360, g.x]);
            return (
              <div
                key={g.id}
                style={{
                  position: 'absolute',
                  left: spreadX,
                  top: dropY,
                  width: g.size,
                  height: g.size,
                  borderRadius: 2,
                  backgroundColor: g.id % 2 === 0 ? COLORS.limeBright : COLORS.limePrimary,
                  opacity: 0.85,
                  boxShadow: `0 0 8px ${COLORS.limeGlow}`,
                }}
              />
            );
          })}
        </>
      )}

      {!showQuestion && (
        <div
          style={{
            position: 'absolute',
            left: cursorX,
            top: cursorY,
            zIndex: 5,
            filter: 'drop-shadow(0 8px 16px rgba(0,0,0,0.5))',
          }}
        >
          <MousePointer2 size={46} color="#FFFFFF" fill="#11181C" />
        </div>
      )}

      {t >= 2.2 && t <= 3.3 && (
        <div
          style={{
            position: 'absolute',
            left: 260,
            top: flyY,
            fontSize: 66,
            display: 'flex',
            gap: 28,
            zIndex: 4,
            transform: `rotate(${Math.sin(t * 10) * 8}deg)`,
          }}
        >
          <span>💸</span>
          <span style={{ transform: 'translateY(38px)' }}>💸</span>
        </div>
      )}

      <AbsoluteFill
        style={{
          justifyContent: 'center',
          alignItems: 'center',
          fontFamily: FONT_FAMILY,
          padding: '0 44px',
          textAlign: 'center',
        }}
      >
        <DraggableElement sceneId={sceneId} elementId="centerText" offsets={offsets}>
          {!showQuestion ? (
            <div>
              <div style={{ fontSize: 38, fontWeight: 600, color: COLORS.textMutedLight }}>
                {prefix}
              </div>
              <div
                style={{
                  fontSize: 62,
                  fontWeight: 800,
                  color: COLORS.textLight,
                  marginTop: 10,
                  letterSpacing: '-0.03em',
                  transform: `scale(${interpolate(wordPop, [0, 1], [0.85, 1])})`,
                }}
              >
                {words[wordIdx] ?? words[0]}
              </div>
            </div>
          ) : (
            <div style={{ transform: `scale(${qEnter})`, opacity: qEnter }}>
              <div
                style={{
                  fontSize: 54,
                  fontWeight: 800,
                  color: COLORS.textLight,
                  lineHeight: 1.18,
                  letterSpacing: '-0.03em',
                }}
              >
                {q1}
              </div>
              <div
                style={{
                  fontSize: 64,
                  fontWeight: 800,
                  color: COLORS.limeBright,
                  lineHeight: 1.15,
                  letterSpacing: '-0.03em',
                  textShadow: `0 0 40px ${COLORS.limeGlow}`,
                }}
              >
                {q2}
              </div>
            </div>
          )}
        </DraggableElement>
      </AbsoluteFill>
    </AmbientBackground>
  );
};
