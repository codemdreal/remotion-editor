import React from 'react';
import { AbsoluteFill, staticFile } from 'remotion';
import { Audio } from '@remotion/media';
import { TransitionSeries, linearTiming, springTiming } from '@remotion/transitions';
import { fade } from '@remotion/transitions/fade';
import { slide } from '@remotion/transitions/slide';
import { wipe } from '@remotion/transitions/wipe';
import { VIDEO_FPS } from './theme';
import { SeoPromoProps } from './types';
import { Scene01Hook } from './scenes/Scene01Hook';
import { Scene02PainFiles } from './scenes/Scene02PainFiles';
import { Scene03PainMessages } from './scenes/Scene03PainMessages';
import { Scene04WastingBudget } from './scenes/Scene04WastingBudget';
import { Scene05MeetBrand } from './scenes/Scene05MeetBrand';
import { Scene06BuiltForOrbit } from './scenes/Scene06BuiltForOrbit';
import { Scene07FeatureCards } from './scenes/Scene07FeatureCards';
import { Scene08WorkspaceFlip } from './scenes/Scene08WorkspaceFlip';
import { Scene09BestPart } from './scenes/Scene09BestPart';
import { Scene10PricingAndCta } from './scenes/Scene10PricingAndCta';

const sec = (s: number) => Math.round(s * VIDEO_FPS);

// Synced to voiceover.wav (59.52s) sentence boundaries
export const SCENE_DURATIONS = {
  s01: sec(4.5),   // 0.00 - 4.20s
  s02: sec(5.05),  // 4.20 - 8.95s
  s03: sec(4.75),  // 8.95 - 13.40s
  s04: sec(5.5),   // 13.40 - 18.60s
  s05: sec(5.1),   // 18.60 - 23.40s
  s06: sec(6.2),   // 23.40 - 29.30s
  s07: sec(10.5),  // 29.30 - 39.50s
  s08: sec(3.7),   // 39.50 - 42.90s
  s09: sec(7.75),  // 42.90 - 50.35s
  s10: sec(9.85),  // 50.35 - 60.20s
};

export const TRANSITION_FRAMES = 18; // 0.3s at 60fps
export const NUM_TRANSITIONS = 9;

export const TOTAL_DURATION_FRAMES =
  Object.values(SCENE_DURATIONS).reduce((acc, d) => acc + d, 0) -
  NUM_TRANSITIONS * TRANSITION_FRAMES;

export const SeoServicePromo: React.FC<SeoPromoProps> = (props) => {
  const tLinear = linearTiming({ durationInFrames: TRANSITION_FRAMES });
  const tSpring = springTiming({ config: { damping: 200 }, durationInFrames: TRANSITION_FRAMES });

  return (
    <AbsoluteFill>
      <Audio src={staticFile('voiceover.wav')} />
      <TransitionSeries>
        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s01}>
          <Scene01Hook />
        </TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={wipe({ direction: 'from-right' })} timing={tSpring} />

        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s02}>
          <Scene02PainFiles />
        </TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={slide({ direction: 'from-bottom' })} timing={tSpring} />

        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s03}>
          <Scene03PainMessages />
        </TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={fade()} timing={tLinear} />

        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s04}>
          <Scene04WastingBudget />
        </TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={wipe({ direction: 'from-left' })} timing={tSpring} />

        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s05}>
          <Scene05MeetBrand brandName={props.brandName} />
        </TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={fade()} timing={tLinear} />

        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s06}>
          <Scene06BuiltForOrbit />
        </TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={slide({ direction: 'from-right' })} timing={tSpring} />

        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s07}>
          <Scene07FeatureCards />
        </TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={fade()} timing={tLinear} />

        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s08}>
          <Scene08WorkspaceFlip brandName={props.brandName} />
        </TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={slide({ direction: 'from-bottom' })} timing={tSpring} />

        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s09}>
          <Scene09BestPart />
        </TransitionSeries.Sequence>
        <TransitionSeries.Transition presentation={fade()} timing={tLinear} />

        <TransitionSeries.Sequence durationInFrames={SCENE_DURATIONS.s10}>
          <Scene10PricingAndCta {...props} />
        </TransitionSeries.Sequence>
      </TransitionSeries>
    </AbsoluteFill>
  );
};
