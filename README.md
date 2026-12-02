# PDF Raster Compact

Portable, low-memory PDF merging and rasterization for large-format
engineering drawings and technical documentation.

## Features

- Recursive PDF discovery and natural filename ordering.
- Independent PDF merging for each source directory.
- Adaptive lossless raster compression.
- Selective omission of pure-white regions.
- Exact indexed-color palettes and selective grayscale encoding.
- Band-based rendering with reduced memory requirements.
- Preservation of visible physical page dimensions and orientation.
- Configurable resolution from 40 to 1200 DPI.
- Offline operation by default.
- Processing reports and page-level DPI verification.
- Original documents remain unchanged.

## Default settings

| Setting | Default |
| --- | --- |
| Resolution | 100 DPI |
| Compression mode | AdaptiveLossless |
| Flate compression level | 9 |
| Target band buffer | 8 MiB |
| Antialiasing | 8 |
| Color | RGB with adaptive encoding |
| Offline mode | Enabled |

The application does not display a settings menu.
Optional parameters override the defaults for the current execution.

## Requirements

- Windows 10 or 11, x64 (AMD64).
- Windows PowerShell 5.1 or PowerShell 7.
- Portable Python 3.13.17.
- PyMuPDF 1.27.2.3.

No conventional software installation, pip installation,
administrator privileges or permanent PATH changes are required.

Portable components must be permitted by your organization's IT policy.

## Portable dependencies

Download the following official packages:

- [Python embeddable distribution](https://www.python.org/ftp/python/3.13.17/python-3.13.17-embed-amd64.zip)
- [PyMuPDF release files](https://pypi.org/project/PyMuPDF/1.27.2.3/#files)

Select the following exact filenames:

    python-3.13.17-embed-amd64.zip
    pymupdf-1.27.2.3-cp310-abi3-win_amd64.whl

Place both packages beside Merge-PDFs.ps1.
Do not rename or manually extract them.

The script verifies SHA-256 hashes before extraction.

The portable runtime is stored under:

    %LOCALAPPDATA%\PDFsPortable\

The same runtime can be reused in subsequent executions.

## Quick start

Open PowerShell in the directory containing Merge-PDFs.ps1.

Inspect the source code before running it.

If permitted by your local IT policy and necessary for trusted scripts:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned
Unblock-File -LiteralPath '.\Merge-PDFs.ps1'
```

Run the application:

```powershell
.\Merge-PDFs.ps1
```

Select the root folder containing the PDFs.

Processing starts automatically using the default settings.

## Optional parameters

| Parameter | Allowed values |
| --- | --- |
| Root | Source directory path |
| Dpi | Integer, 40-1200 |
| Mode | AdaptiveLossless or Standard |
| CompressionLevel | Integer, 1-9 |
| BandMiB | Integer, 2-64 |
| AntiAlias | 0, 2, 4, 6 or 8 |
| Gray | Convert to grayscale |
| Offline | Enabled by default |
| PythonPath | Path to an existing Python executable |

### Higher resolution

```powershell
.\Merge-PDFs.ps1 -Dpi 200
```

### Lower memory requirements

```powershell
.\Merge-PDFs.ps1 -BandMiB 4
```

### Faster compression

```powershell
.\Merge-PDFs.ps1 -CompressionLevel 6
```

### Direct folder selection

```powershell
.\Merge-PDFs.ps1 -Root 'C:\Documents\Projects'
```

### Grayscale output

```powershell
.\Merge-PDFs.ps1 -Gray
```

### Single-image-per-page mode

```powershell
.\Merge-PDFs.ps1 -Mode Standard
```

### Combined options

```powershell
.\Merge-PDFs.ps1 -Dpi 400 -BandMiB 4 -CompressionLevel 9
```

### Optional official component downloads

```powershell
.\Merge-PDFs.ps1 -Offline:$false
```

Downloads require confirmation. Document processing remains local.

### Existing Python environment

```powershell
.\Merge-PDFs.ps1 -PythonPath 'C:\Python\python.exe'
```

The selected Python environment must provide PyMuPDF.

## Output structure

    _PDF_RESULTS_YYYYMMDD_HHMMSS_xxxxxx/
        COMBINED.pdf
        IMAGE_100DPI.pdf
        Subfolder A/
            COMBINED.pdf
            IMAGE_100DPI.pdf
        Summary.csv
        PDF_Order.csv
        Page_DPI.csv
        Processing.log

Only folders containing source PDFs receive output documents.

The original visible PDF content is preserved in COMBINED.pdf.
The image PDF contains rasterized pages without selectable text.

Previously generated result directories are excluded from discovery,
including directories created by earlier localized versions.

Reports use semicolon-delimited CSV and decimal points.

## Adaptive lossless compression

The renderer processes each page in horizontal bands.
The adaptive encoder subdivides these bands into smaller blocks.

Completely white regions are omitted. Naturally grayscale regions
are encoded using grayscale. Blocks with suitable exact color
palettes use indexed-color encoding. Other blocks remain RGB.

Flate compression preserves the selected representation without
additional pixel losses.

No near-white threshold or color quantization is applied in the
default mode.

Lossless compression refers to the rasterized pixels, not to the
original PDF's vector information or editability.

## Privacy and security

PDF processing is performed locally.

Offline mode is enabled by default. Optional network access is used
only to obtain official runtime dependencies after confirmation.

The script implements no document-upload service or telemetry.

Generated reports may contain absolute local paths and confidential
filenames. Do not publish documents, reports, logs or portable runtimes.

## Troubleshooting

### CommandNotFoundException

Confirm the working directory and filename:

```powershell
Get-Location
Get-ChildItem -File -Name '*Merge*'
```

### Execution policy errors

```powershell
Get-ExecutionPolicy -List
```

Follow your organization's security requirements.
Do not override managed corporate policies.

### Missing components

Check the exact package filenames and official download sources.
Do not bypass SHA-256 validation.

### Memory limitations

Try a smaller band buffer:

```powershell
.\Merge-PDFs.ps1 -BandMiB 2
```

The buffer is a target for pixel bands, not a hard limit on total
process memory. Complex source documents may require additional RAM.

### Incomplete runtime

If the application identifies an incomplete portable runtime,
follow its diagnostic message before retrying.

## Limitations

- Rasterized files may be larger than vector originals.
- Rasterization removes text selectability and vector editability.
- High-DPI large-format sheets may require substantial time and memory.
- Some PDF viewers may display very large images incorrectly.
- Band rendering and block placement can behave differently across
  PDF viewers and printers.
- Verify page counts, readability and physical printing scale before
  using the rasterized output as a final deliverable.
- Compatibility with every possible PDF is not guaranteed.

## License

GNU Affero General Public License, version 3.

See LICENSE and THIRD_PARTY_NOTICES.md.

Distributed without warranty.