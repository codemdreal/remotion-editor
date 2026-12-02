import React from 'react';
import { AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { GlowingSwoop } from '../components/GlowingSwoop';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';
import { FileSpreadsheet, AlertTriangle, Link2Off, SearchX } from 'lucide-react';

const FLOATING_FILES = [
  { id: 'file1', label: 'Keywords.csv', x: 110, y: 260, rot: -12, delay: 0.55, Icon: FileSpreadsheet, badge: 'CSV' },
  { id: 'file2', label: 'Page #4', x: 450, y: 400, rot: 10, delay: 0.75, Icon: SearchX, badge: 'RANK' },
  { id: 'file3', label: '404 Errors', x: 130, y: 760, rot: 8, delay: 0.95, Icon: Link2Off, badge: 'ERR' },
  { id: 'file4', label: 'Audit_v9.xls', x: 440, y: 900, rot: -9, delay: 1.15, Icon: AlertTriangle, badge: 'XLS' },
];

type SceneProps = {
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene02PainFiles: React.FC<SceneProps> = ({ sceneId, params = {}, offsets }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const line1 = (params.line1 as string) || 'Still Guessing';
  const highlight = (params.highlight as string) || 'Google Rankings';
  const line3 = (params.line3 as string) || 'through...';

  const panX = interpolate(t, [0, 3.0], [180, -140], {
    easing: Easing.inOut(Easing.cubic),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const camScale = interpolate(t, [0, 3.0], [0.96, 1.06], { extrapolateRight: 'clamp' });
  const titleEnter = spring({ frame, fps, config: SPRINGS.snappy });

  return (
    <AmbientBackground variant="dark">
      <GlowingSwoop
        path="M -80 440 Q 260 280 420 520 T 820 340"
        color={COLORS.yellowGlow}
        strokeWidth={12}
        startSec={0.05}
        durationSec={1.35}
      />

      <AbsoluteFill
        style={{
          justifyContent: 'center',
          alignItems: 'center',
          fontFamily: FONT_FAMILY,
          padding: '0 44px',
          transform: `scale(${camScale})`,
        }}
      >
        <DraggableElement sceneId={sceneId} elementId="headline" offsets={offsets} style={{ zIndex: 2 }}>
          <div
            style={{
              transform: `translateX(${panX * 0.4}px)`,
              opacity: titleEnter,
              textAlign: 'center',
            }}
          >
            <div style={{ fontSize: 48, fontWeight: 700, color: COLORS.textLight, lineHeight: 1.2, letterSpacing: '-0.03em' }}>
              {line1}
            </div>
            <div
              style={{
                fontSize: 56,
                fontWeight: 800,
                color: COLORS.limeBright,
                lineHeight: 1.15,
                letterSpacing: '-0.03em',
                textShadow: `0 0 40px ${COLORS.limeGlow}`,
              }}
            >
              {highlight}
            </div>
            <div style={{ fontSize: 42, fontWeight: 600, color: COLORS.textMutedLight, marginTop: 8 }}>
              {line3}
            </div>
          </div>
        </DraggableElement>

        {FLOATING_FILES.map((item, idx) => {
          const pop = spring({
            frame: Math.max(0, frame - item.delay * fps),
            fps,
            config: SPRINGS.bouncy,
          });
          const floatY = Math.sin(t * 2.6 + idx * 1.4) * 16;
          const wobbleRot = item.rot + Math.cos(t * 2 + idx) * 2.5;
          const Icon = item.Icon;

          return (
            <DraggableElement
              key={item.id}
              sceneId={sceneId}
              elementId={item.id}
              offsets={offsets}
              style={{
                position: 'absolute',
                left: item.x + panX * 0.3,
                top: item.y + floatY,
                zIndex: 1,
              }}
            >
              <div
                style={{
                  transform: `perspective(900px) scale(${pop}) rotate(${wobbleRot}deg) rotateY(${idx % 2 === 0 ? 10 : -10}deg)`,
                  opacity: pop,
                  backgroundColor: 'rgba(18, 54, 28, 0.92)',
                  border: '1.5px solid rgba(140, 230, 46, 0.5)',
                  borderRadius: 18,
                  padding: '14px 18px',
                  display: 'flex',
                  alignItems: 'center',
                  gap: 12,
                  boxShadow: '0 20px 44px rgba(0, 0, 0, 0.5), 0 0 28px rgba(140, 230, 46, 0.25)',
                }}
              >
                <div
                  style={{
                    width: 44,
                    height: 44,
                    borderRadius: 12,
                    backgroundColor: 'rgba(140, 230, 46, 0.2)',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                  }}
                >
                  <Icon size={24} color={COLORS.limeBright} />
                </div>
                <div>
                  <div style={{ fontSize: 11, fontWeight: 800, color: COLORS.limeBright }}>
                    {item.badge}
                  </div>
                  <div style={{ fontSize: 16, fontWeight: 700, color: COLORS.textLight }}>
                    {item.label}
                  </div>
                </div>
              </div>
            </DraggableElement>
          );
        })}
      </AbsoluteFill>
    </AmbientBackground>
  );
};
