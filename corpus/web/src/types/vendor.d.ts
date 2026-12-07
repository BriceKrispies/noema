// Minimal shapes for the vendored libraries. The browser resolves the bare specifiers
// through the import map in each page; tsc only needs these declarations.

declare module "three" {
  export class Vector3 {
    constructor(x?: number, y?: number, z?: number);
    x: number;
    y: number;
    z: number;
    set(x: number, y: number, z: number): this;
  }
  export class Object3D {
    position: Vector3;
    rotation: { x: number; y: number; z: number };
    add(...objects: Object3D[]): this;
  }
  export class Scene extends Object3D {
    background: unknown;
  }
  export class PerspectiveCamera extends Object3D {
    constructor(fov?: number, aspect?: number, near?: number, far?: number);
    aspect: number;
    updateProjectionMatrix(): void;
    lookAt(x: number, y: number, z: number): void;
  }
  export class BoxGeometry {
    constructor(width?: number, height?: number, depth?: number);
    dispose(): void;
  }
  export class MeshNormalMaterial {
    dispose(): void;
  }
  export class Mesh extends Object3D {
    constructor(geometry?: BoxGeometry, material?: MeshNormalMaterial);
    geometry: BoxGeometry;
    material: MeshNormalMaterial;
  }
  export interface WebGLRendererParameters {
    canvas?: HTMLCanvasElement;
    antialias?: boolean;
    alpha?: boolean;
  }
  export class WebGLRenderer {
    constructor(parameters?: WebGLRendererParameters);
    domElement: HTMLCanvasElement;
    setPixelRatio(value: number): void;
    setSize(width: number, height: number, updateStyle?: boolean): void;
    render(scene: Scene, camera: PerspectiveCamera): void;
    dispose(): void;
  }
}

declare module "fflate" {
  export function zipSync(data: Record<string, Uint8Array>, options?: { level?: number }): Uint8Array;
  export function strToU8(text: string): Uint8Array;
  export function unzipSync(data: Uint8Array): Record<string, Uint8Array>;
}

declare module "nanoid" {
  export function nanoid(size?: number): string;
  export const urlAlphabet: string;
}
