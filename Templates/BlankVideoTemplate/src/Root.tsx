import React from 'react';
import { Composition, CalculateMetadataFunction } from 'remotion';
import { DynamicComposition, DynamicProjectProps } from './DynamicComposition';
import projectData from './projectData.json';

const computeTotalFrames = (props: DynamicProjectProps): number => {
  if (!props.scenes || props.scenes.length === 0) {
    const fps = props.composition.fps || 60;
    return Math.max(60, (props.composition.targetDurationSeconds || 30) * fps);
  }
  const raw = props.scenes.reduce((acc, s) => acc + Math.max(30, s.durationFrames), 0);
  const overlap = props.scenes.slice(1).reduce((acc, s) => {
    if (s.transitionIn && s.transitionIn.type !== 'none') {
      return acc + Math.max(0, s.transitionIn.durationFrames);
    }
    return acc;
  }, 0);
  return Math.max(60, raw - overlap);
};

const calculateMetadata: CalculateMetadataFunction<DynamicProjectProps> = ({ props }) => {
  return {
    durationInFrames: computeTotalFrames(props),
    fps: props.composition.fps || 60,
    width: props.composition.width || 720,
    height: props.composition.height || 1280,
  };
};

export const RemotionRoot: React.FC = () => {
  const defaults = projectData as unknown as DynamicProjectProps;
  return (
    <Composition
      id={defaults.composition.id || 'MainVideo'}
      component={DynamicComposition}
      durationInFrames={computeTotalFrames(defaults)}
      fps={defaults.composition.fps || 60}
      width={defaults.composition.width || 720}
      height={defaults.composition.height || 1280}
      defaultProps={defaults}
      calculateMetadata={calculateMetadata}
    />
  );
};
