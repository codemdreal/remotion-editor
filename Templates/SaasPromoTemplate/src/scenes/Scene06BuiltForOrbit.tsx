import React from 'react';
import { AbsoluteFill, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';
import { Building2, ShoppingBag, Laptop, Briefcase } from 'lucide-react';

type SceneProps = {
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const Scene06BuiltForOrbit: React.FC<SceneProps> = ({ sceneId, params = {}, offsets }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const centerTitle = (params.centerTitle as string) || 'Built For';
  const nodeLabels = Array.isArray(params.nodes) && params.nodes.length >= 4
    ? (params.nodes as string[])
    : ['SaaS Teams', 'E-Commerce', 'Local Brands', 'B2B Agencies'];

  const nodes = [
    { id: 'node1', label: nodeLabels[0], angle: -0.6, radius: 225, Icon: Laptop, delay: 0.15 },
    { id: 'node2', label: nodeLabels[1], angle: 0.9, radius: 265, Icon: ShoppingBag, delay: 0.3 },
    { id: 'node3', label: nodeLabels[2], angle: 2.4, radius: 225, Icon: Building2, delay: 0.45 },
    { id: 'node4', label: nodeLabels[3], angle: 3.9, radius: 265, Icon: Briefcase, delay: 0.6 },
  ];

  const titlePop = spring({ frame, fps, config: SPRINGS.bouncy });
  const radarScale = 1 + (t % 1.4) * 0.35;
  const radarOpacity = Math.max(0, 0.35 - (t % 1.4) * 0.25);

  return (
    <AmbientBackground variant="dark">
      <AbsoluteFill style={{ justifyContent: 'center', alignItems: 'center', pointerEvents: 'none' }}>
        <div
          style={{
            position: 'absolute',
            width: 300,
            height: 300,
            borderRadius: '50%',
            border: '2px solid rgba(163, 247, 69, 0.5)',
            transform: `scale(${radarScale})`,
            opacity: radarOpacity,
          }}
        />
        {[340, 480, 620].map((size, idx) => (
          <div
            key={idx}
            style={{
              position: 'absolute',
              width: size,
              height: size,
              borderRadius: '50%',
              border: '1.5px dashed rgba(140, 230, 46, 0.28)',
              transform: `rotate(${t * (idx % 2 === 0 ? 15 : -12)}deg)`,
            }}
          />
        ))}
      </AbsoluteFill>

      <svg width="720" height="1280" style={{ position: 'absolute', inset: 0, pointerEvents: 'none' }}>
        {nodes.map((node, idx) => {
          const currentAngle = node.angle + t * 0.55;
          const cx = 360 + Math.cos(currentAngle) * node.radius;
          const cy = 640 + Math.sin(currentAngle) * node.radius;
          return (
            <line
              key={idx}
              x1="360"
              y1="640"
              x2={cx}
              y2={cy}
              stroke="rgba(163, 247, 69, 0.22)"
              strokeWidth="1.5"
              strokeDasharray="4 6"
            />
          );
        })}
      </svg>

      <AbsoluteFill
        style={{
          justifyContent: 'center',
          alignItems: 'center',
          fontFamily: FONT_FAMILY,
          transform: `scale(${titlePop})`,
          opacity: titlePop,
        }}
      >
        <DraggableElement sceneId={sceneId} elementId="centerTitle" offsets={offsets}>
          <div
            style={{
              fontSize: 60,
              fontWeight: 800,
              color: COLORS.limeBright,
              letterSpacing: '-0.03em',
              textShadow: `0 0 42px ${COLORS.limeGlow}`,
            }}
          >
            {centerTitle}
          </div>
        </DraggableElement>
      </AbsoluteFill>

      {nodes.map((node) => {
        const pop = spring({
          frame: Math.max(0, frame - node.delay * fps),
          fps,
          config: SPRINGS.bouncy,
        });
        const currentAngle = node.angle + t * 0.55;
        const cx = 360 + Math.cos(currentAngle) * node.radius;
        const cy = 640 + Math.sin(currentAngle) * node.radius;
        const Icon = node.Icon;

        return (
          <DraggableElement
            key={node.id}
            sceneId={sceneId}
            elementId={node.id}
            offsets={offsets}
            style={{ position: 'absolute', left: cx - 56, top: cy - 56, width: 112 }}
          >
            <div
              style={{
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                gap: 8,
                transform: `scale(${pop})`,
                opacity: pop,
                fontFamily: FONT_FAMILY,
              }}
            >
              <div
                style={{
                  width: 74,
                  height: 74,
                  borderRadius: '50%',
                  backgroundColor: COLORS.limePrimary,
                  border: '3px solid #FFFFFF',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  boxShadow: `0 0 30px ${COLORS.limeGlow}`,
                }}
              >
                <Icon size={32} color="#062311" strokeWidth={2.5} />
              </div>
              <div
                style={{
                  backgroundColor: 'rgba(13, 20, 16, 0.92)',
                  border: '1px solid rgba(255,255,255,0.2)',
                  padding: '4px 12px',
                  borderRadius: 999,
                  fontSize: 13,
                  fontWeight: 700,
                  color: '#FFFFFF',
                  whiteSpace: 'nowrap',
                }}
              >
                {node.label}
              </div>
            </div>
          </DraggableElement>
        );
      })}
    </AmbientBackground>
  );
};
