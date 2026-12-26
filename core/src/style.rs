use super::{color, shader::rgb};
use anyhow::{Result, ensure};
use serde::Deserialize;
use std::fmt::Write;

/// Pattern size, clock rate and colour pass. The palette runs from shadow to highlight.
#[derive(Clone, Debug, Deserialize, PartialEq)]
#[serde(default, deny_unknown_fields)]
pub struct Style {
    pub scale: f32,
    pub brightness: f32,
    pub saturation: f32,
    pub contrast: f32,
    pub speed: f32,
    pub palette: Option<[String; 5]>,
}

impl Default for Style {
    fn default() -> Self {
        Self {
            scale: 1.0,
            brightness: 1.0,
            saturation: 1.0,
            contrast: 1.0,
            speed: 1.0,
            palette: None,
        }
    }
}

impl Style {
    pub(super) fn validate(&self) -> Result<()> {
        ensure!(
            (0.25..=4.0).contains(&self.scale),
            "style.scale must be in 0.25..4"
        );
        for v in [self.brightness, self.saturation, self.contrast, self.speed] {
            ensure!(
                (0.0..=3.0).contains(&v),
                "style multipliers must be in 0..3"
            );
        }
        if let Some(palette) = &self.palette {
            for hex in palette {
                color(hex)?;
            }
        }
        Ok(())
    }

    pub(super) fn write_glsl(&self, gl: &mut String, interactive: bool) -> Result<()> {
        if interactive {
            gl.push_str("uniform vec3 dg_adjust;\nuniform float dg_scale;\nuniform float dg_speed;\nuniform bool dg_tint;\nuniform vec3 dg_palette[5];\n");
        } else {
            writeln!(gl, "const float dg_scale = {:?};", self.scale)?;
            writeln!(
                gl,
                "const vec3 dg_adjust = vec3({:?}, {:?}, {:?});\nconst float dg_speed = {:?};",
                self.brightness, self.saturation, self.contrast, self.speed
            )?;
        }
        gl.push_str("vec3 dg_grade(vec3 c) {\n");
        if interactive || self.palette.is_some() {
            if interactive {
                gl.push_str("    if (dg_tint) {\n");
            } else {
                gl.push_str("    {\n        vec3 dg_palette[5];\n");
                for (i, hex) in self.palette.iter().flatten().enumerate() {
                    writeln!(gl, "        dg_palette[{i}] = {};", rgb(hex)?)?;
                }
            }
            // Reserve more resolution for the shadows of dark desktop artwork.
            gl.push_str(
                "        float v = dot(c, vec3(0.2126, 0.7152, 0.0722));
        c = mix(dg_palette[0], dg_palette[1], smoothstep(0.0, 0.14, v));
        c = mix(c, dg_palette[2], smoothstep(0.14, 0.32, v));
        c = mix(c, dg_palette[3], smoothstep(0.32, 0.58, v));
        c = mix(c, dg_palette[4], smoothstep(0.58, 0.94, v));
    }\n",
            );
        }
        gl.push_str(
            "    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = mix(vec3(luma), c, dg_adjust.y);
    return ((c - 0.22) * dg_adjust.z + 0.22) * dg_adjust.x;
}\n",
        );
        Ok(())
    }
}
