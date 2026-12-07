// A small rotating mesh preview built with three. Falls back to text without WebGL.
import * as THREE from "three";
import { css } from "../templates.js";
import type { Tool } from "../generated/api-types.js";

const PANEL_STYLE = css`
  [data-widget="laser-panel"] canvas { display: block; max-width: 100%; }
`;

function tryRenderer(): THREE.WebGLRenderer | null {
  try {
    return new THREE.WebGLRenderer({ antialias: true, alpha: true });
  } catch {
    return null;
  }
}

export function mount(host: HTMLElement, tool: Tool): void {
  host.dataset.widget = "laser-panel";
  host.dataset.state = "loading";
  const renderer = tryRenderer();
  if (!renderer) {
    host.textContent = `${tool.name}: no WebGL, showing text only`;
    host.dataset.state = "fallback";
    return;
  }
  document.adoptedStyleSheets = [...document.adoptedStyleSheets, PANEL_STYLE];
  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(35, 16 / 9, 0.1, 100);
  camera.position.set(0, 0, 4);
  const mesh = new THREE.Mesh(new THREE.BoxGeometry(1.4, 1.4, 1.4), new THREE.MeshNormalMaterial());
  scene.add(mesh);
  renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
  renderer.setSize(320, 180, false);
  host.replaceChildren(renderer.domElement);
  host.dataset.state = "ready";
  const frame = (): void => {
    mesh.rotation.y += 0.01 * (tool.toolClass + 1);
    renderer.render(scene, camera);
    requestAnimationFrame(frame);
  };
  requestAnimationFrame(frame);
}
