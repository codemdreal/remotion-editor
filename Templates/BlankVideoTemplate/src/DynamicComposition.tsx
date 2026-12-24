import React from 'react';
import { AbsoluteFill, staticFile, Sequence } from 'remotion';
import { Audio } from '@remotion/media';
import { TransitionSeries, linearTiming, springTiming } from '@remotion/transitions';
import { fade } from '@remotion/transitions/fade';
import { slide } from '@remotion/transitions/slide';
import { wipe } from '@remotion/transitions/wipe';
import { ElementOffset } from './components/DraggableElement';
import { BrandLogo } from './components/BrandLogo';
import { BlankTitleScene } from './scenes/BlankTitleScene';

export type DynamicSceneClip = {
  id: string;
  type: string;
  title: string;
  durationFrames: number;
  theme: 'light' | 'dark';
  transitionIn: {
    type: string;
    durationFrames: number;
  };
  params: Record<string, unknown>;
  offsets?: Record<string, ElementOffset>;
};

export type DynamicAudioClip = {
  id: string;
  name: string;
  filePath: string;
  startFrame: number;
  durationFrames: number;
  volume: number;
  kind?: 'voiceover' | 'sfx' | 'music' | 'other';
  sfxType?: 'whoosh' | 'tick' | 'sting';
};

export type DynamicProjectProps = {
  version: number;
  projectName: string;
  composition: {
    id: string;
    width: number;
    height: number;
    fps: number;
    targetDurationSeconds?: number;
    brandName: string;
    logoPath?: string | null;
    websiteUrl: string;
    ctaText: string;
    headlineTag: string;
    primaryColor: string;
    brandEndCardEnabled?: boolean | null;
    exportFormats?: string[] | null;
    darkBgColor: string;
    lightBgColor: string;
  };
  scenes: DynamicSceneClip[];
  audioTracks: DynamicAudioClip[];
};

const renderScene = (scene: DynamicSceneClip, comp: DynamicProjectProps['composition']) => {
  return (
    <BlankTitleScene
      brandName={comp.brandName}
      websiteUrl={comp.websiteUrl}
      theme={scene.theme || 'dark'}
      sceneId={scene.id}
      params={scene.params || {}}
      offsets={scene.offsets || {}}
    />
  );
};

const renderTransition = (type: string, durationFrames: number) => {
  const tLinear = linearTiming({ durationInFrames: durationFrames });
  const tSpring = springTiming({ config: { damping: 200 }, durationInFrames: durationFrames });

  switch (type) {
    case 'wipe-right':
      return <TransitionSeries.Transition presentation={wipe({ direction: 'from-right' })} timing={tSpring} />;
    case 'wipe-left':
      return <TransitionSeries.Transition presentation={wipe({ direction: 'from-left' })} timing={tSpring} />;
    case 'slide-right':
      return <TransitionSeries.Transition presentation={slide({ direction: 'from-right' })} timing={tSpring} />;
    case 'slide-bottom':
      return <TransitionSeries.Transition presentation={slide({ direction: 'from-bottom' })} timing={tSpring} />;
    case 'fade':
    default:
      return <TransitionSeries.Transition presentation={fade()} timing={tLinear} />;
  }
};

export const DynamicComposition: React.FC<DynamicProjectProps> = ({ projectName, composition, scenes: allScenes, audioTracks }) => {
  // Brand end card toggle: off = pricing/CTA end-card scenes never render.
  const scenes = composition.brandEndCardEnabled === false
    ? allScenes.filter((s) => s.type !== 'pricing_cta')
    : allScenes;
  return (
    <AbsoluteFill>
      {audioTracks.map((track) => {
        // Keep subfolders (e.g. sfx/whoosh.wav); strip only leading slashes.
        const fileName = track.filePath.replace(/^\/+/, '');
        return (
          <Sequence key={track.id} from={Math.max(0, track.startFrame)}>
            <Audio src={staticFile(fileName)} volume={track.volume ?? 1} />
          </Sequence>
        );
      })}

      {scenes.length === 0 ? (
        <AbsoluteFill
          style={{
            backgroundColor: '#0A0E14',
            justifyContent: 'center',
            alignItems: 'center',
            fontFamily: 'system-ui, -apple-system, sans-serif',
            color: '#94A3B8',
            textAlign: 'center',
            padding: 40,
          }}
        >
          <div style={{ fontSize: 28, fontWeight: 700, color: '#FFFFFF', marginBottom: 10 }}>
            {projectName || composition.brandName || 'New Video Project'}
          </div>
          <div style={{ fontSize: 16, opacity: 0.78, maxWidth: 440, lineHeight: 1.5 }}>
            Empty timeline — drop a sample video in sample/ and ask Antigravity with @AGENTS.md to generate scenes.
          </div>
        </AbsoluteFill>
      ) : (
        <TransitionSeries>
          {scenes.map((scene, idx) => (
            <React.Fragment key={scene.id}>
              {idx > 0 && scene.transitionIn.type !== 'none' && scene.transitionIn.durationFrames > 0
                ? renderTransition(scene.transitionIn.type, scene.transitionIn.durationFrames)
                : null}
              <TransitionSeries.Sequence durationInFrames={Math.max(30, scene.durationFrames)}>
                {renderScene(scene, composition)}
              </TransitionSeries.Sequence>
            </React.Fragment>
          ))}
        </TransitionSeries>
      )}
      {composition.logoPath ? (
        <div style={{ position: 'absolute', top: 36, left: 40, zIndex: 50 }}>
          <BrandLogo logoPath={composition.logoPath} />
        </div>
      ) : null}
    </AbsoluteFill>
  );
};
