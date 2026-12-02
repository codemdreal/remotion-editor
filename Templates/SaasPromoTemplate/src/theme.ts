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
  // Backgrounds
  lightBg: '#F9FBF7',
  darkBg: '#041C0D',
  darkBgDeep: '#021208',

  // Brand Lime / Emerald Accents
  limePrimary: '#8CE62E',
  limeBright: '#A3F745',
  limeGlow: 'rgba(140, 230, 46, 0.45)',
  limeSoft: 'rgba(140, 230, 46, 0.16)',
  yellowGlow: '#E8FF47',

  // Text
  textDark: '#11181C',
  textMutedDark: '#5B676D',
  textLight: '#FFFFFF',
  textMutedLight: '#9FB5A6',

  // Surfaces
  cardLight: '#FFFFFF',
  cardDark: '#0D1410',
  cardDarkBorder: 'rgba(255, 255, 255, 0.1)',
  cardLightBorder: 'rgba(17, 24, 28, 0.08)',

  // Status
  red: '#F04438',
  amber: '#F79009',
  blue: '#2E90FA',
  emerald: '#12B76A',
} as const;

export const SPRINGS = {
  smooth: { damping: 200 },
  snappy: { damping: 22, stiffness: 220, mass: 0.9 },
  bouncy: { damping: 10, stiffness: 150, mass: 0.8 },
  heavy: { damping: 18, stiffness: 90, mass: 1.4 },
} as const;
