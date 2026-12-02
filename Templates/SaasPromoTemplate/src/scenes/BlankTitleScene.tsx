import React from 'react';
import { AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import { AmbientBackground } from '../components/AmbientBackground';
import { DraggableElement, ElementOffset } from '../components/DraggableElement';
import { COLORS, FONT_FAMILY, SPRINGS } from '../theme';
import { Sparkles } from 'lucide-react';

type BlankTitleSceneProps = {
  brandName: string;
  websiteUrl: string;
  theme?: 'light' | 'dark';
  sceneId?: string;
  params?: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export const BlankTitleScene: React.FC<BlankTitleSceneProps> = ({
  brandName,
  websiteUrl,
  theme = 'dark',
  sceneId,
  params = {},
  offsets,
}) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;

  const kicker = (params.kicker as string) || 'NEW VIDEO PROJECT';
  const headline = (params.headline as string) || 'Your Story Starts Here';
  const subtitle = (params.subtitle as string) || 'Edit this text in the Scene Inspector or drag it anywhere on canvas.';

  const isLight = theme === 'light';
  const enter = spring({ frame, fps, config: SPRINGS.snappy });
  const textOpacity = interpolate(frame, [0, 8], [0.92, 1], { extrapolateRight: 'clamp' });
  const camScale = interpolate(t, [0, 5.0], [1, 1.03], { extrapolateRight: 'clamp' });

  return (
    <AmbientBackground variant={theme}>
      <AbsoluteFill
        style={{
          justifyContent: 'center',
          alignItems: 'center',
          padding: '0 48px',
          fontFamily: FONT_FAMILY,
          opacity: textOpacity,
          transform: `scale(${camScale})`,
          textAlign: 'center',
        }}
      >
        <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 20, maxWidth: 640 }}>
          <DraggableElement sceneId={sceneId} elementId="kicker" offsets={offsets}>
            <div
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 8,
                backgroundColor: isLight ? COLORS.limeSoft : 'rgba(140, 230, 46, 0.16)',
                border: '1px solid rgba(140, 230, 46, 0.45)',
                color: isLight ? '#2E6B05' : COLORS.limeBright,
                padding: '8px 18px',
                borderRadius: 999,
                fontSize: 15,
                fontWeight: 800,
                letterSpacing: '0.06em',
                transform: `scale(${interpolate(enter, [0, 1], [0.9, 1])})`,
              }}
            >
              <Sparkles size={15} />
              {kicker}
            </div>
          </DraggableElement>

          <DraggableElement sceneId={sceneId} elementId="headline" offsets={offsets}>
            <div
              style={{
                fontSize: 60,
                fontWeight: 800,
                color: isLight ? COLORS.textDark : COLORS.textLight,
                lineHeight: 1.12,
                letterSpacing: '-0.03em',
              }}
            >
              {headline}
            </div>
          </DraggableElement>

          <DraggableElement sceneId={sceneId} elementId="subtitle" offsets={offsets}>
            <div
              style={{
                fontSize: 22,
                fontWeight: 500,
                color: isLight ? COLORS.textMutedDark : COLORS.textMutedLight,
                lineHeight: 1.4,
                maxWidth: 520,
              }}
            >
              {subtitle}
            </div>
          </DraggableElement>

          <DraggableElement sceneId={sceneId} elementId="brandBadge" offsets={offsets}>
            <div
              style={{
                marginTop: 18,
                padding: '10px 20px',
                borderRadius: 12,
                backgroundColor: isLight ? 'rgba(17, 24, 28, 0.06)' : 'rgba(255, 255, 255, 0.08)',
                border: isLight ? '1px solid rgba(17, 24, 28, 0.1)' : '1px solid rgba(255, 255, 255, 0.14)',
                fontSize: 16,
                fontWeight: 700,
                color: isLight ? COLORS.textDark : COLORS.textLight,
              }}
            >
              {brandName} • {websiteUrl}
            </div>
          </DraggableElement>
        </div>
      </AbsoluteFill>
    </AmbientBackground>
  );
};
