// The same GLSL as driftwm, with editable values supplied as uniforms.
export function renderer(canvas) {
  const gl = canvas.getContext("webgl", {
    alpha: false,
    antialias: false,
    depth: false,
    stencil: false,
  });
  if (!gl) return null;
  gl.getExtension("OES_standard_derivatives");
  function compile(kind, source) {
    const shader = gl.createShader(kind);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
      const error = gl.getShaderInfoLog(shader);
      gl.deleteShader(shader);
      throw new Error(error);
    }
    return shader;
  }
  const vertex = compile(
    gl.VERTEX_SHADER,
    `
    attribute vec2 pos;
    varying vec2 v_coords;
    void main() {
      gl_Position = vec4(pos, 0.0, 1.0);
      v_coords = vec2(0.5) + pos * vec2(0.5, -0.5);
    }
  `,
  );
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
  gl.enableVertexAttribArray(0);
  let current;
  let u;
  function load(source) {
    const program = gl.createProgram();
    const fragment = compile(gl.FRAGMENT_SHADER, source);
    gl.attachShader(program, vertex);
    gl.attachShader(program, fragment);
    gl.deleteShader(fragment);
    gl.bindAttribLocation(program, 0, "pos");
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
      const error = gl.getProgramInfoLog(program);
      gl.deleteProgram(program);
      throw new Error(error);
    }
    if (current) gl.deleteProgram(current);
    current = program;
    gl.useProgram(program);
    const names = [
      "size",
      "u_camera",
      "u_zoom",
      "u_time",
      "u_camera_velocity",
      "u_zoom_velocity",
      "dg_adjust",
      "dg_scale",
      "dg_speed",
      "dg_tint",
      "dg_palette[0]",
    ];
    u = Object.fromEntries(names.map((name) => [name, gl.getUniformLocation(program, name)]));
  }
  function draw(view, style, velocity) {
    if (!current) return;
    const [w, h] = view.size;
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w;
      canvas.height = h;
      gl.viewport(0, 0, w, h);
    }
    const width = w / view.zoom,
      height = h / view.zoom;
    gl.uniform2f(u.size, width, height);
    gl.uniform2f(u.u_camera, view.center[0] - width / 2, view.center[1] - height / 2);
    gl.uniform1f(u.u_zoom, view.zoom);
    gl.uniform2f(u.u_camera_velocity, velocity[0], velocity[1]);
    gl.uniform1f(u.u_zoom_velocity, velocity[2]);
    gl.uniform1f(u.u_time, view.time);
    gl.uniform1f(u.dg_scale, style.scale);
    gl.uniform1f(u.dg_speed, style.speed);
    gl.uniform3f(u.dg_adjust, style.brightness, style.saturation, style.contrast);
    gl.uniform1i(u.dg_tint, style.palette ? 1 : 0);
    if (style.palette) {
      const channels = style.palette.flatMap((hex) =>
        [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255),
      );
      gl.uniform3fv(u["dg_palette[0]"], channels);
    }
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }
  return { load, draw };
}
