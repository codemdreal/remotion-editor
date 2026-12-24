import React from 'react';

export type ElementOffset = { x: number; y: number };

type DraggableElementProps = {
  sceneId?: string;
  elementId: string;
  offsets?: Record<string, ElementOffset>;
  style?: React.CSSProperties;
  children: React.ReactNode;
};

export const DraggableElement: React.FC<DraggableElementProps> = ({
  sceneId,
  elementId,
  offsets,
  style,
  children,
}) => {
  const offset = offsets?.[elementId] ?? { x: 0, y: 0 };

  return (
    <div
      data-scene-id={sceneId ?? ''}
      data-drag-id={elementId}
      data-offset-x={offset.x}
      data-offset-y={offset.y}
      style={{
        position: style?.position ?? 'relative',
        ...style,
        transform: `translate(${offset.x}px, ${offset.y}px) ${style?.transform ?? ''}`.trim(),
        cursor: 'grab',
      }}
    >
      {children}
    </div>
  );
};
