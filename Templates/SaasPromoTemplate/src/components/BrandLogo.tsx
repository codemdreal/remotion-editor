import React from 'react';
import { Img, staticFile } from 'remotion';

/** User's own logo from project assets/ (synced to public/assets/).
 *  composition.logoPath is set automatically when assets/logo.* exists.
 *  Renders the exact file given — never redrawn. */
export const BrandLogo: React.FC<{ logoPath?: string | null; height?: number }> = ({ logoPath, height = 64 }) => {
  if (!logoPath) return null;
  return (
    <Img
      src={staticFile(logoPath.replace(/^\/+/, ''))}
      style={{ height, width: 'auto', objectFit: 'contain' }}
    />
  );
};
