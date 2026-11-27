# PikeReader

PikeReader is a MATLAB GUIDE application developed to inspect and process videos of light scattered by **single levitated microdroplets**. It works with legacy AVT/Allied Vision **Pike camera** AVI recordings (640 × 480, 16-bit raw image frames), which were used to study angular light scattering, often described as Mie scattering.

This repository preserves a later version of the program, including the optical configuration for a system with **aspheric lenses**. The earlier source distribution associated with the original publication is available separately in [RayTracingCUDA_TJ](https://github.com/sigrond/RayTracingCUDA_TJ).

## What the program does

The input is a Pike AVI movie; the main result is a time series of angular scattering intensities for the **red, green and blue** channels. The workflow is as follows:

1. Read and demosaic the raw camera frames; display individual frames or a sum of frames.
2. Load the geometry of either the **Bigger Chamber** or **Smaller Chamber** (`SetSystem_Big.m`, `SetSystem_Small.m`), including the relevant lenses and detector configuration.
3. Use the **Viewfinder**, lens-axis location and **Viewport** parameters to relate CCD pixel positions to observation angles. The red and green/blue channels use separately calculated angular scales to account for differences in the optical geometry.
4. Define regions of interest (ROIs) and background masks, removing unwanted image regions and selecting the useful band around the droplet's equatorial scattering plane.
5. On request, use the CUDA-accelerated **Find I(theta,t)** function to perform background handling and intensity correction and smooth/average the masked data along the angular coordinate.

The processing produces **700 angular samples per channel**, for each processed movie frame. It exports the arrays `I_R`, `I_G`, `I_B` (intensity vs. angle and time) and the corresponding angle vectors `ThetaR`, `ThetaG`, `ThetaB` to the MATLAB base workspace. The correction matrices may be provided by a previously saved setup; their default values are unity.

**Angular convention:** This archived code determines a pixel-to-observation-angle relationship, but comments in `PikeReader.m` note that an additional 90° or 270° offset may be necessary for some illumination directions. Such a beam-direction adjustment is **not applied automatically** in the `Find I(theta,t)` callback. Verify the angle convention against the experimental geometry before quantitative interpretation; do not assume complete non-normal-incidence correction.

## Requirements and use

The preserved binaries were tested on **64-bit Windows 7**:

| Operation | MATLAB R2015b | MATLAB R2019a |
| --- | --- | --- |
| GUI, AVI browsing and ordinary setup/viewing | **Working** | **Working** |
| **Find I(theta,t)** using supplied `IntensCalc.mexw64` | **Working** | **Does not start** |

These are results for the actual tested installations, not a guarantee for other MATLAB/Windows versions. The ordinary program needs **MATLAB with Image Processing Toolbox** and the supplied Windows 64-bit MEX binaries. The working accelerated pipeline additionally used a compatible NVIDIA GPU/driver, **CUDA 7.5 runtime** (`cudart64_75.dll`) and **Visual C++ 2013 runtime**. `Curve Fitting Toolbox` is associated with the separate MRFin project, not the core PikeReader workflow.

1. Keep `PikeReader.m` and `PikeReader.fig` together with the other top-level `.m` files and `.mexw64` binaries. In MATLAB, set this directory as the current folder (or put the files on the MATLAB path).
2. **Start from `PikeReader.m`, never `PikeReader.fig`.** Run the following command, or open `PikeReader.m` and press **Run**:

   ```matlab
   PikeReader
   ```

3. Select **Bigger Chamber** or **Smaller Chamber** and load a compatible Pike AVI movie. Adjust the Viewfinder, optical setup and ROI/background masks as needed.
4. **Keep all R, G and B checkboxes selected**, especially when using **Find I(theta,t)**. The developer's operational note dated **13 October 2021** states that all three channels are needed; using only one or two channels is not a validated processing mode.
5. To generate the angular intensity time series, press **Find I(theta,t)** in the tested **R2015b** environment. The standard GUI works in the tested R2019a installation, but its archived GPU MEX does not execute there.

If the GUI works but **Find I(theta,t)** fails, first check the RGB selections, then the MATLAB release and CUDA/Visual C++ runtime dependencies. The supplied binary is not a portable replacement for a modern CUDA MEX build.

**Recording format note:** The capture filter (codec) is **ARW6**. The older AVI-reader comments incorrectly calls it **ADW6**. The implementation targets the **specific original raw 16-bit Pike AVI layout** rather than arbitrary AVI files.

## Components and recovered sources

| Component | Purpose |
| --- | --- |
| `PikeReader.m` + `PikeReader.fig` | Main MATLAB GUIDE application and layout |
| `SetSystem_Big.m`, `SetSystem_Small.m` | Experimental chamber and optical-system geometry |
| `AviReadPike_Split.m` + `avimex_Split.mexw64` | Read raw Pike AVI frames |
| `demosaic_c_mex.mexw64` | Convert the recorded Bayer data into RGB frames |
| `Calculate_m.m`, `Lensmaker.m`, `prepare_circle.m` | Optical and display helpers |
| `IntensCalc.mexw64` | **Optional:** GPU-accelerated conversion of the film to `I(theta,t)` |
| `src/mex/` | Recovered native C/C++/CUDA sources and legacy build configuration |

`IntensCalc` is called **only** by the **Find I(theta,t)** button: it is **not required** for normal viewing or for configuring the aspheric-lens geometry. Its historical interface takes 12 inputs and returns three intensity arrays, consistent with the existing GUI callback.

**MRFin is a separate project**, not included here. The MRFin button checks for `MRfin.m` on the MATLAB path; if available, the program saves parameters and launches MRFin. If it is missing, the button displays an informational message without interrupting PikeReader. This behavior has been tested.

For a more recent version of `Calculate_m.m`, refer to [Refractive-index-dispersion-and-thermal-coefficients](https://github.com/Trankwery/Refractive-index-dispersion-and-thermal-coefficients). The included copy is retained for compatibility.

### Native build provenance

The archived **Windows 64-bit MEX binaries have not been rebuilt or modified**. Recovered sources are `src/mex/avimex_Split.cpp`, `src/mex/demosaic_c_mex.c`, and the full project-local source set under `src/mex/IntensCalc/` (`IntensCalc.cu`, `IntensCalc_CUDA.cu/.cuh`, `IntensCalc_CUDA_kernel.cu/.cuh`, `CyclicBuffer.cpp/.hpp`, `MovingAverage_CUDA_kernel.cu/.cuh`, `JunkStruct.h`). The `FrameReader.hpp` reference in `IntensCalc.cu` is commented out.

The original IntensCalc sources record this **historical, machine-specific** command (not a tested, modern build recipe):

```text
nvmex -f nvmexopts64.bat IntensCalc.cu IntensCalc_CUDA_kernel.cu IntensCalc_CUDA.cu CyclicBuffer.cpp MovingAverage_CUDA_kernel.cu -IC:\CUDA\include -IC:\CUDA\inc -LC:\cuda\lib\x64 -lcufft -lcudart -lcuda COMPFLAGS="$COMPFLAGS -std=c++11"
```

`src/mex/IntensCalc/build/legacy/nvmexopts64.bat` was recovered with the source. It matches the archived MEX's **Visual Studio 2013**, **sm_30** and **CUDA 7.5** characteristics. The 32-bit `nvmexopts32.bat`, `IntensCalc.cpp`, `MovingAverage.cu` and `IntensityCalculation.txt` are retained as historical or test material, rather than required final-build inputs. `demosaic_c_mex.c` uses the legacy 32-bit MEX dimension API; `mex -compatibleArrayDims src/mex/demosaic_c_mex.c` is a possible command to test (not validated).

The generic external **NVMEX** frontend, NVIDIA CUDA Samples helper headers and MATLAB/CUDA SDK headers are **not bundled**. Moreover, most recovered CUDA sources are dated **December 2016**, later than the archived **September 2016** binary. The archived MEX was validated at runtime in R2015b, **not rebuilt reproducibly**; this repository does not claim reproducible builds or support for modern MATLAB/CUDA environments.

## Authors and contributors

The following history is based on the maintainer's notes in `PikeReader.m` and preserved source-file attribution, rather than a complete chronological change log:

- **Gennadiy Derkachov** — original conception and first implementation of PikeReader.
- **Tomasz Jakubczyk** — substantial subsequent development and speed-up of data processing with C++ and CUDA, including MEX components, during student placements and as engineering thesis.
- **Daniel Jakubczyk** — adaptations for optical systems using aspheric lenses, other modifications, and later maintenance.
- **Szymon Migacz** — original AVI-reader code later adapted within PikeReader (see `avimex_Split.cpp`); substantial contributions to the **separately maintained MRFin** project, some of whose code historically overlapped with the PikeReader work.

The included **`Calculate_m.m`** was developed with contributions from **Daniel Jakubczyk, Anastasiya Derkachova, Tho Do Duc, Gennadiy Derkachov, Kwasi Nyandey, and Sima Alikhanzadeh-Arani**; see its own header. Individual source-file author notices remain intact. The people named here are not necessarily all copyright owners of every file in the archive.

All the work was carried out as part of scientific research conducted at the Institute of Physics of the Polish Academy of Sciences.

## License and reference

PikeReader is distributed under the **[BSD 3-Clause License](LICENSE)**, following the collaborators' reported agreement to make the code available. See the `LICENSE` file for terms; preserve existing source-level attributions. This license applies to the contributed software material, **not** to MATLAB, the CUDA SDK, third-party tooling, or the independently maintained MRFin project. Historical build-options files are retained for provenance and may contain externally derived configuration material.

**Publication describing the software:** G. Derkachov, T. Jakubczyk, D. Jakubczyk, J. Archer, M. Woźniak, “Fast data preprocessing with Graphics Processing Units for inverse problem solving in light-scattering measurements,” *Journal of Quantitative Spectroscopy and Radiative Transfer* **195** (2017), 189–195. https://doi.org/10.1016/j.jqsrt.2017.01.008
