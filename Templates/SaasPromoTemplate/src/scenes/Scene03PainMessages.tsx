import React from 'react';
import { AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';
import { MessageCircleWarning, TrendingDown } from 'lucide-react';

type SceneProps = {
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene03PainMessages: React.FC<SceneProps> = ({ sceneId, params = {}, offsets }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const messages = [
    {
      id: 'msg1',
      sender: (params.msg1Sender as string) || 'Founder / Team',
      text: (params.msg1Text as string) || 'Why did our organic traffic drop 38%?',
      time: 'now',
      y: 250,
      x: 42,
      rot: -2.5,
      delay: 0.1,
    },
    {
      id: 'msg2',
      sender: (params.msg2Sender as string) || 'Sales Lead',
      text: (params.msg2Text as string) || 'Competitors are ranking #1 for our top keywords!',
      time: '2m ago',
      y: 530,
      x: 64,
      rot: 2,
      delay: 0.55,
    },
    {
      id: 'msg3',
      sender: (params.msg3Sender as string) || 'Marketing',
      text: (params.msg3Text as string) || 'Zero qualified inbound leads this week...',
      time: '5m ago',
      y: 820,
      x: 38,
      rot: -1.8,
      delay: 1.05,
    },
  ];

  const camDrift = interpolate(t, [0, 2.6], [12, -16], { extrapolateRight: 'clamp' });

  return (
    <AmbientBackground variant="dark">
      <AbsoluteFill style={{ fontFamily: FONT_FAMILY, transform: `translateY(${camDrift}px)` }}>
        {[
          { id: 'pill1', label: '-42% Clicks', x: 460, y: 140, rot: 12, delay: 0.2 },
          { id: 'pill2', label: 'Pos #18', x: 60, y: 430, rot: -10, delay: 0.55 },
          { id: 'pill3', label: 'CTR 0.4%', x: 490, y: 720, rot: 8, delay: 0.85 },
          { id: 'pill4', label: 'High Bounce', x: 110, y: 1020, rot: -6, delay: 1.05 },
        ].map((pill, idx) => {
          const s = spring({
            frame: Math.max(0, frame - pill.delay * fps),
            fps,
            config: SPRINGS.bouncy,
          });
          const bob = Math.sin(t * 2.8 + idx) * 10;
          return (
            <DraggableElement
              key={pill.id}
              sceneId={sceneId}
              elementId={pill.id}
              offsets={offsets}
              style={{ position: 'absolute', left: pill.x, top: pill.y + bob }}
            >
              <div
                style={{
                  transform: `scale(${s}) rotate(${pill.rot}deg)`,
                  backgroundColor: 'rgba(240, 68, 56, 0.18)',
                  border: '1px solid rgba(240, 68, 56, 0.5)',
                  borderRadius: 999,
                  padding: '8px 16px',
                  display: 'flex',
                  alignItems: 'center',
                  gap: 6,
                  color: '#FDA29B',
                  fontSize: 15,
                  fontWeight: 700,
                  boxShadow: '0 8px 20px rgba(240, 68, 56, 0.2)',
                }}
              >
                <TrendingDown size={16} color="#F04438" />
                {pill.label}
              </div>
            </DraggableElement>
          );
        })}

        {messages.map((msg, idx) => {
          const enter = spring({
            frame: Math.max(0, frame - msg.delay * fps),
            fps,
            config: SPRINGS.bouncy,
          });
          const floatY = Math.sin(t * 2.2 + idx * 1.2) * 7;
          const slideY = interpolate(enter, [0, 1], [36, 0]);

          return (
            <DraggableElement
              key={msg.id}
              sceneId={sceneId}
              elementId={msg.id}
              offsets={offsets}
              style={{ position: 'absolute', left: msg.x, top: msg.y + floatY + slideY, width: 610 }}
            >
              <div
                style={{
                  transform: `scale(${enter}) rotate(${msg.rot}deg)`,
                  opacity: enter,
                  backgroundColor: 'rgba(250, 252, 250, 0.98)',
                  borderRadius: 24,
                  padding: '20px 24px',
                  boxShadow: '0 26px 56px rgba(0, 0, 0, 0.5)',
                  display: 'flex',
                  alignItems: 'center',
                  gap: 16,
                }}
              >
                <div
                  style={{
                    position: 'relative',
                    width: 52,
                    height: 52,
                    borderRadius: 14,
                    backgroundColor: COLORS.red,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    flexShrink: 0,
                  }}
                >
                  <MessageCircleWarning size={28} color="#FFFFFF" />
                  <div
                    style={{
                      position: 'absolute',
                      top: -6,
                      right: -6,
                      width: 20,
                      height: 20,
                      borderRadius: '50%',
                      backgroundColor: '#11181C',
                      color: '#FFFFFF',
                      fontSize: 11,
                      fontWeight: 800,
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                      border: '2px solid #FFFFFF',
                    }}
                  >
                    {idx + 1}
                  </div>
                </div>
                <div style={{ flex: 1 }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 4 }}>
                    <span style={{ fontSize: 15, fontWeight: 800, color: COLORS.textDark }}>{msg.sender}</span>
                    <span style={{ fontSize: 13, fontWeight: 500, color: COLORS.textMutedDark }}>{msg.time}</span>
                  </div>
                  <div style={{ fontSize: 19, fontWeight: 600, color: '#2B353B', lineHeight: 1.3 }}>
                    {msg.text}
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
