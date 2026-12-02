import { loadFont } from '@remotion/google-fonts/PlusJakartaSans';

const { fontFamily } = loadFont('normal', {
  weights: ['400', '500', '600', '700', '800'],
  subsets: ['latin'],
});

export const FONT_FAMILY = fontFamily;

export const VIDEO_WIDTH = 720;
export const VIDEO_HEIGHT = 1280;
export const VIDEO_FPS = 60;

export const COLORS = {
  lightBg: '#F8FAFC',
  darkBg: '#090D14',
  darkBgDeep: '#05070B',

  limePrimary: '#3B82F6',
  limeBright: '#60A5FA',
  limeGlow: 'rgba(59, 130, 246, 0.4)',
  limeSoft: 'rgba(59, 130, 246, 0.14)',

  textDark: '#0F172A',
  textMutedDark: '#475569',
  textLight: '#FFFFFF',
  textMutedLight: '#94A3B8',
} as const;

export const SPRINGS = {
  smooth: { damping: 200 },
  snappy: { damping: 22, stiffness: 220, mass: 0.9 },
  bouncy: { damping: 10, stiffness: 150, mass: 0.8 },
  heavy: { damping: 18, stiffness: 90, mass: 1.4 },
} as const;
