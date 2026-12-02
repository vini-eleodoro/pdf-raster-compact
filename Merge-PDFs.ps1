#requires -Version 5.1
# SPDX-License-Identifier: AGPL-3.0-only
<#
.SYNOPSIS
  Merge PDFs by folder and generate adaptively compressed image PDFs.
  Defaults: 100 DPI, Flate level 9, 8 MiB bands, offline mode.
.DESCRIPTION
  Windows 10/11 x64; Windows PowerShell 5.1 or PowerShell 7.
  No conventional installation, PATH or registry changes.
  Uses portable Python and PyMuPDF extracted under LOCALAPPDATA.
  Offline by default. Place both official packages beside the script.
  Use -Offline:$false to allow optional component downloads.
  Local processing, without document uploads.
  Original files remain unchanged.
  Image PDFs contain no OCR or selectable text.
  Visible physical page dimensions are preserved.
  Resolution: 40 to 1200 DPI; no automatic DPI reduction.
  AdaptiveLossless omits pure white and uses exact grayscale,
  indexed-color palettes or RGB encoding.
  Standard mode uses one Flate-compressed image per page.
.EXAMPLE
  .\Merge-PDFs.ps1
.EXAMPLE
  .\Merge-PDFs.ps1 -Root 'C:\Documents' -Dpi 150 -CompressionLevel 6
.EXAMPLE
  .\Merge-PDFs.ps1 -Dpi 60 -Gray -Offline
.NOTES
  Python 3.13.17: Python Software Foundation License.
  PyMuPDF 1.27.2.3: AGPL-3.0 or commercial license.
  See LICENSE and THIRD_PARTY_NOTICES.md.
  Follow applicable organizational IT policies.
#>
[CmdletBinding()]
param(
    [string]$Root,
    [ValidateRange(40,1200)][int]$Dpi = 100,
    [ValidateSet('AdaptiveLossless','Standard')][string]$Mode = 'AdaptiveLossless',
    [ValidateRange(1,9)][int]$CompressionLevel = 9,
    [ValidateRange(2,64)][int]$BandMiB = 8,
    [ValidateSet(0,2,4,6,8)][int]$AntiAlias = 8,
    [switch]$Gray,
    [switch]$Offline = $true,
    [string]$PythonPath
)

$ErrorActionPreference = 'Stop'
$pythonVersion = '3.13.17'
$wheelVersion = '1.27.2.3'
$pythonFile = "python-$pythonVersion-embed-amd64.zip"
$pythonHash = '9e35319bffedab8b36ad44d8f377cb4f1733bcec257a0b6d04d94f01486ddb38'
$wheelFile = "pymupdf-$wheelVersion-cp310-abi3-win_amd64.whl"
$wheelHash = 'd20f68ef15195e073071dbc4ae7455257c7889af7584e39df490c0a92728526e'
$pythonUrl = "https://www.python.org/ftp/python/$pythonVersion/$pythonFile"
$wheelMeta = "https://pypi.org/pypi/PyMuPDF/$wheelVersion/json"
$cache = Join-Path $env:LOCALAPPDATA 'PDFsPortable'
$runtimeDir = Join-Path $cache "python-$pythonVersion-pymupdf-$wheelVersion-x64"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Select-RootFolder {
    $dialog = $null
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.Description = 'Select the root folder containing PDFs and subfolders.'
        $dialog.ShowNewFolderButton = $false
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.SelectedPath }
        return $null
    }
    catch {
        Write-Host 'Folder picker unavailable. Enter the path manually.' -ForegroundColor Yellow
        return (Read-Host 'Root folder').Trim().Trim('"')
    }
    finally { if ($dialog) { $dialog.Dispose() } }
}

function Confirm-Hash {
    param([string]$Path, [string]$Expected)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "File not found: $Path" }
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    if ($actual -ine $Expected) { throw "SHA-256 mismatch: $Path. The file will not be used." }
}

function Get-LocalPackage {
    param([string]$FileName)
    $locations = @((Join-Path $PSScriptRoot $FileName), (Join-Path $cache $FileName))
    foreach ($p in $locations) { if (Test-Path -LiteralPath $p -PathType Leaf) { return $p } }
    return $null
}

function Download-Verified {
    param([string]$Url, [string]$Path, [string]$Hash)
    $partial = "$Path.download"
    try {
        Write-Host "Downloading: $Url"
        Invoke-WebRequest -Uri $Url -OutFile $partial -UseBasicParsing -ErrorAction Stop
        Confirm-Hash -Path $partial -Expected $Hash
        Move-Item -LiteralPath $partial -Destination $Path -ErrorAction Stop
    }
    finally { if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force } }
}

function Test-PdfEngine {
    param([string]$Exe)
    # Do not modify corporate execution policies. A blocked exe must remain blocked.
    & $Exe -X utf8 -c 'import pymupdf as p; d=p.open(); d.new_page(); print(p.VersionBind); d.close()'
    if ($LASTEXITCODE -ne 0) { throw "PDF engine test failed (exit code $LASTEXITCODE). See the Python message above." }
}

function Resolve-PdfEngine {
    if ($PythonPath) {
        $item = Get-Item -LiteralPath $PythonPath -ErrorAction Stop
        if ($item.PSIsContainer -or $item.Extension -ine '.exe') { throw 'Provide the full path to python.exe.' }
        Test-PdfEngine -Exe $item.FullName | Out-Host
        return $item.FullName
    }
    $exe = Join-Path $runtimeDir 'python.exe'
    $ready = Join-Path $runtimeDir 'ready.txt'
    if ((Test-Path -LiteralPath $exe -PathType Leaf) -and (Test-Path -LiteralPath $ready -PathType Leaf)) {
        Test-PdfEngine -Exe $exe | Out-Host
        return $exe
    }
    if (-not [Environment]::Is64BitOperatingSystem) { throw 'This portable edition requires Windows x64.' }
    $arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    if ($arch -ne 'AMD64') { throw "Portable package for Windows x64 (AMD64). Detected architecture: $arch." }
    [void][IO.Directory]::CreateDirectory($cache)
    $zip = Get-LocalPackage -FileName $pythonFile
    $wheel = Get-LocalPackage -FileName $wheelFile
    if (-not $zip -or -not $wheel) {
        if ($Offline) {
            throw "Offline mode: place $pythonFile and $wheelFile next to the script or in $cache."
        }
        Write-Host "`nFirst use: official portable components will be downloaded (approximately 30 MB in total)." -ForegroundColor Cyan
        Write-Host "Local destination: $runtimeDir"
        Write-Host 'No installer, administrator privileges or document uploads.'
        Write-Host 'Sources: python.org, pypi.org and files.pythonhosted.org. SHA-256 will be verified.'
        Write-Host 'Confirm only if your IT policy permits portable executables.'
        $allow = (Read-Host 'Allow component downloads? [Y/N]').Trim()
        if ($allow -notin @('Y','YES')) { throw 'Download not authorized. No component executed.' }
        $oldProtocol = [Net.ServicePointManager]::SecurityProtocol
        try {
            [Net.ServicePointManager]::SecurityProtocol = $oldProtocol -bor [Net.SecurityProtocolType]::Tls12
            if (-not $zip) {
                $zip = Join-Path $cache $pythonFile
                Download-Verified -Url $pythonUrl -Path $zip -Hash $pythonHash
            }
            if (-not $wheel) {
                $meta = Invoke-RestMethod -Uri $wheelMeta -ErrorAction Stop
                $asset = @($meta.urls | Where-Object { $_.filename -ceq $wheelFile -and $_.digests.sha256 -ieq $wheelHash })
                if ($asset.Count -ne 1 -or ([uri]$asset[0].url).Scheme -ne 'https' -or ([uri]$asset[0].url).Host -ne 'files.pythonhosted.org') {
                    throw 'The expected official PyMuPDF package was not found or its hash does not match.'
                }
                $wheel = Join-Path $cache $wheelFile
                Download-Verified -Url $asset[0].url -Path $wheel -Hash $wheelHash
            }
        }
        finally { [Net.ServicePointManager]::SecurityProtocol = $oldProtocol }
    }
    Confirm-Hash -Path $zip -Expected $pythonHash
    Confirm-Hash -Path $wheel -Expected $wheelHash
    Write-Host 'Extracting verified portable packages...' -ForegroundColor Cyan
    $stage = Join-Path $cache ('staging_' + [guid]::NewGuid().ToString('N'))
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, $stage)
        $site = Join-Path $stage 'Lib\site-packages'
        [void][IO.Directory]::CreateDirectory($site)
        [IO.Compression.ZipFile]::ExtractToDirectory($wheel, $site)
        # The embeddable distribution uses isolated ._pth paths. No pip or registry required.
        $pth = Join-Path $stage 'python313._pth'
        if (-not (Test-Path -LiteralPath $pth -PathType Leaf)) { throw 'Unexpected Python package structure.' }
        [IO.File]::WriteAllLines($pth, [string[]]@('python313.zip','.','Lib\site-packages','import site'), [Text.Encoding]::ASCII)
        Test-PdfEngine -Exe (Join-Path $stage 'python.exe') | Out-Host
        [IO.File]::WriteAllText((Join-Path $stage 'ready.txt'), "Python $pythonVersion | PyMuPDF $wheelVersion", $utf8NoBom)
        if (Test-Path -LiteralPath $runtimeDir) { throw "An incomplete portable folder already exists: $runtimeDir. Rename it manually before retrying." }
        [IO.Directory]::Move($stage,$runtimeDir)
    }
    finally { if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force } }
    return $exe
}

# Embedded Python engine. Processing is local and uses no networking libraries.
$engine = @'
# -*- coding: utf-8 -*-
import argparse
import csv
import ctypes
import datetime as dt
import gc
import hashlib
import math
import os
from pathlib import Path
import re
import shutil
import stat
import sys
import uuid
import zlib

import pymupdf as pdf

PREFIX = '_PDF_RESULTS_'
DPI_MIN, DPI_MAX = 40, 1200
SUMMARY = ['Folder','PDF_Files','Pages','Original_Bytes','Combined_Bytes','Image_Bytes','Reduction_Percent','DPI','Mode','Compression','Flate_Level','Band_MiB','Antialiasing','Color','Status','Note','Combined_PDF','Image_PDF']
ORDER = ['Folder','Order','File','Pages','First_Page','Last_Page']
PAGE_FIELDS = ['Folder','Page','Width_mm','Height_mm','Width_px','Height_px','Requested_DPI','Effective_DPI_X','Effective_DPI_Y','Bands','Raw_Raster_Bytes','Mode','Compression','Image_Blocks','Gray_Blocks','Indexed_Blocks','RGB_Blocks','Omitted_White_Pixels','Omitted_Pixels_Percent']


def natural_key(name):
    return tuple((1, int(x)) if x.isdigit() else (0, x.casefold()) for x in re.split(r'(\d+)', name))


def atomic_csv(path, fields, rows):
    tmp = path.with_name(path.name + '.partial')
    with tmp.open('w', newline='', encoding='utf-8-sig') as f:
        writer = csv.DictWriter(f, fieldnames=fields, delimiter=';', extrasaction='ignore')
        writer.writeheader()
        writer.writerows(rows)
    os.replace(tmp, path)


def format_number(v, digits=2):
    return f'{v:.{digits}f}'


def available_memory():
    if os.name == 'nt':
        class MemoryStatus(ctypes.Structure):
            _fields_ = [('dwLength', ctypes.c_ulong), ('dwMemoryLoad', ctypes.c_ulong)] + [(k, ctypes.c_ulonglong) for k in ('ullTotalPhys','ullAvailPhys','ullTotalPageFile','ullAvailPageFile','ullTotalVirtual','ullAvailVirtual','ullAvailExtendedVirtual')]
        mem = MemoryStatus()
        mem.dwLength = ctypes.sizeof(mem)
        if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(mem)):
            return int(min(mem.ullAvailPhys, mem.ullAvailPageFile))
    else:
        try:
            return os.sysconf('SC_AVPHYS_PAGES') * os.sysconf('SC_PAGE_SIZE')
        except (ValueError, OSError, AttributeError):
            pass
    return None


def preflight_page(page, dpi, gray):
    w, h = page.rect.width, page.rect.height
    if not math.isfinite(w) or not math.isfinite(h) or min(w, h) <= 0:
        raise ValueError('Invalid page dimensions.')
    # Nearest integer pixels; retain physical dimensions, including custom sheet sizes.
    pw, ph = max(1, round(w*dpi/72)), max(1, round(h*dpi/72))
    return w, h, pw, ph


class ImagePdfWriter:
    """Write a single Flate image per page, streaming bands into one zlib stream."""
    def __init__(self, file, pages):
        self.file, self.pages, self.count = file, pages, 0
        self.offsets = {0: 0}
        self.file.write(b'%PDF-1.4\n%\xe2\xe3\xcf\xd3\n')
        self.obj(1, b'<< /Type /Catalog /Pages 2 0 R >>')
        kids = ' '.join(f'{3 + 4*i} 0 R' for i in range(pages))
        self.obj(2, f'<< /Type /Pages /Count {pages} /Kids [ {kids} ] >>'.encode('ascii'))

    def begin(self, n):
        self.offsets[n] = self.file.tell()
        self.file.write(f'{n} 0 obj\n'.encode('ascii'))

    def obj(self, n, value):
        self.begin(n)
        self.file.write(value + b'\nendobj\n')

    def stream(self, n, dictionary, data):
        self.begin(n)
        self.file.write(f'<< {dictionary} /Length {len(data)} >>\nstream\n'.encode('ascii'))
        self.file.write(data)
        self.file.write(b'\nendstream\nendobj\n')

    def add(self, w, h, pw, ph, bands, gray, level):
        if self.count >= self.pages:
            raise ValueError('Page count exceeded.')
        n = 3 + 4*self.count
        ws, hs = f'{w:.8f}', f'{h:.8f}'
        color = '/DeviceGray' if gray else '/DeviceRGB'
        channels = 1 if gray else 3
        self.obj(n, f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {ws} {hs}] /Resources << /XObject << /Im0 {n+1} 0 R >> >> /Contents {n+2} 0 R >>'.encode('ascii'))
        self.begin(n+1)
        self.file.write(f'<< /Type /XObject /Subtype /Image /Width {pw} /Height {ph} /ColorSpace {color} /BitsPerComponent 8 /Filter /FlateDecode /Interpolate false /Length {n+3} 0 R >>\nstream\n'.encode('ascii'))
        start = self.file.tell()
        compressor = zlib.compressobj(level)
        raw_count = 0
        band_count = 0
        # All strips become a SINGLE image object, not a mosaic of PDF images.
        for chunk in bands:
            raw_count += len(chunk)
            band_count += 1
            self.file.write(compressor.compress(chunk))
            del chunk
        if raw_count != pw*ph*channels:
            raise ValueError(f'Incomplete raster: {raw_count} of {pw*ph*channels} bytes.')
        self.file.write(compressor.flush())
        length = self.file.tell()-start
        self.file.write(b'\nendstream\nendobj\n')
        self.obj(n+3, str(length).encode('ascii'))
        self.stream(n+2, '', f'q\n{ws} 0 0 {hs} 0 0 cm\n/Im0 Do\nQ\n'.encode('ascii'))
        self.count += 1
        return band_count, raw_count

    def finish(self):
        if self.count != self.pages:
            raise ValueError('Incomplete image PDF.')
        pos = self.file.tell()
        size = 3 + 4*self.pages
        if pos >= 10**10 or max(self.offsets.values()) >= 10**10:
            raise ValueError('Image PDF exceeds the 10 GB writer limit.')
        self.file.write(f'xref\n0 {size}\n0000000000 65535 f \n'.encode('ascii'))
        for n in range(1, size):
            self.file.write(f'{self.offsets[n]:010d} 00000 n \n'.encode('ascii'))
        self.file.write(f'trailer\n<< /Size {size} /Root 1 0 R >>\nstartxref\n{pos}\n%%EOF\n'.encode('ascii'))


def crop_white(data, width, height, channels):
    """Exact white only; retain even pixels with value 254 in one channel."""
    stride = width*channels
    x0, y0, x1, y1 = width, height, 0, 0
    for y in range(height):
        row = data[y*stride:(y+1)*stride]
        left = len(row)-len(row.lstrip(b'\xff'))
        if left == stride:
            continue
        right = len(row.rstrip(b'\xff'))
        x0 = min(x0,left//channels)
        x1 = max(x1,(right+channels-1)//channels)
        y0, y1 = min(y0,y), y+1
    if y1 == 0:
        return None
    cropped = b''.join(data[y*stride+x0*channels:y*stride+x1*channels] for y in range(y0,y1))
    return x0,y0,x1-x0,y1-y0,cropped


def adaptive_encode(data, gray, level):
    """Choose the smallest exact representation. No quantization or threshold."""
    cs = '/DeviceGray' if gray else '/DeviceRGB'
    best = (cs,zlib.compress(data,level),'Gray' if gray else 'RGB')
    if gray:
        return best
    r,g,b = data[0::3],data[1::3],data[2::3]
    if r == g == b:
        return '/DeviceGray',zlib.compress(r,level),'Gray'
    # Discover an exact palette, stopping early if it cannot fit in 8 bits.
    colors = set()
    for start in range(0,len(r),4096):
        end = start+4096
        colors.update(zip(r[start:end],g[start:end],b[start:end]))
        if len(colors)>256:
            return best
    palette = sorted(colors)
    index = {color:i for i,color in enumerate(palette)}
    indices = bytes(map(index.__getitem__,zip(r,g,b)))
    table = bytes(c for color in palette for c in color)
    pal_cs = f'[/Indexed /DeviceRGB {len(palette)-1} <{table.hex()}>]'
    encoded = zlib.compress(indices,level)
    if len(encoded)+len(pal_cs)<len(best[1])+len(best[0]):
        return pal_cs,encoded,'Indexed'
    return best


class AdaptivePdfWriter(ImagePdfWriter):
    """Stream small, independent, losslessly encoded raster XObjects to disk."""
    def __init__(self,file,pages):
        self.file,self.pages,self.count = file,pages,0
        self.offsets = {0:0}
        self.next_id = 3
        self.kids = []
        self.file.write(b'%PDF-1.4\n%\xe2\xe3\xcf\xd3\n')

    def alloc(self):
        n = self.next_id
        self.next_id += 1
        return n

    def add(self,w,h,pw,ph,bands,gray,level):
        if self.count>=self.pages:
            raise ValueError('Page count exceeded.')
        channels = 1 if gray else 3
        stride = pw*channels
        refs,commands,records = [],[],[]
        stats = dict(Images=0,Gray=0,Indexed=0,RGB=0,White=0)
        y,band_count = 0,0
        for chunk in bands:
            if not len(chunk) or len(chunk)%stride:
                raise ValueError('Invalid band size.')
            rows = len(chunk)//stride
            if y+rows>ph:
                raise ValueError('Raster exceeds page size.')
            band_count += 1
            for x in range(0,pw,512):
                tw = min(512,pw-x)
                a,b = x*channels,(x+tw)*channels
                tile = b''.join(chunk[j*stride+a:j*stride+b] for j in range(rows))
                crop = crop_white(tile,tw,rows,channels)
                if crop is None:
                    stats['White'] += tw*rows
                    continue
                dx,dy,iw,ih,data = crop
                stats['White'] += tw*rows-iw*ih
                cs,encoded,kind = adaptive_encode(data,gray,level)
                n = self.alloc()
                name = f'Im{len(refs)}'
                self.stream(n,f'/Type /XObject /Subtype /Image /Width {iw} /Height {ih} /ColorSpace {cs} /BitsPerComponent 8 /Filter /FlateDecode /Interpolate false',encoded)
                refs.append(f'/{name} {n} 0 R')
                commands.append(f'q\n{iw*w/pw:.10f} 0 0 {ih*h/ph:.10f} {(x+dx)*w/pw:.10f} {(ph-y-dy-ih)*h/ph:.10f} cm\n/{name} Do\nQ\n')
                records.append((n,iw,ih,hashlib.sha256(encoded).digest()))
                stats[kind] += 1
            y += rows
        if y!=ph:
            raise ValueError(f'Incomplete raster: {y} of {ph} rows.')
        content = ''.join(commands).encode('ascii')
        content_id = self.alloc()
        self.stream(content_id,'',content)
        page_id = self.alloc()
        self.obj(page_id,f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {w:.8f} {h:.8f}] /Resources << /XObject << {" ".join(refs)} >> >> /Contents {content_id} 0 R >>'.encode('ascii'))
        self.kids.append(page_id)
        self.count += 1
        stats['Images'] = len(records)
        stats['records'] = records
        stats['content'] = content
        return band_count,pw*ph*channels,stats

    def finish(self):
        if self.count!=self.pages:
            raise ValueError('Incomplete image PDF.')
        self.obj(1,b'<< /Type /Catalog /Pages 2 0 R >>')
        kids = ' '.join(f'{n} 0 R' for n in self.kids)
        self.obj(2,f'<< /Type /Pages /Count {self.pages} /Kids [ {kids} ] >>'.encode('ascii'))
        pos = self.file.tell()
        if pos>=10**10:
            raise ValueError('Image PDF exceeds the 10 GB writer limit.')
        self.file.write(f'xref\n0 {self.next_id}\n0000000000 65535 f \n'.encode('ascii'))
        for n in range(1,self.next_id):
            self.file.write(f'{self.offsets[n]:010d} 00000 n \n'.encode('ascii'))
        self.file.write(f'trailer\n<< /Size {self.next_id} /Root 1 0 R >>\nstartxref\n{pos}\n%%EOF\n'.encode('ascii'))


def open_source(path):
    doc = pdf.open(str(path), filetype='pdf')
    if doc.needs_pass or doc.is_encrypted or not doc.is_pdf or doc.page_count < 1:
        doc.close()
        raise ValueError(f'Invalid, empty or password-protected PDF: {path}')
    return doc


def render_bands(page, w, h, pw, ph, gray, band_mib, progress=None, max_rows=None):
    channels = 1 if gray else 3
    row_bytes = pw*channels
    # Bound the pixel buffer rather than refusing a whole large sheet. MuPDF may
    # still need additional memory for the display list, transparency and images.
    target = band_mib*1024**2
    available = available_memory()
    if available is not None:
        target = min(target, max(2*1024**2, available//16))
    guard = 4  # overlap to keep antialiasing continuous at band boundaries
    rows = max(1, target//row_bytes - 2*guard)
    if max_rows is not None:
        rows = min(rows,max_rows)
    total_bands = (ph+rows-1)//rows
    sx, sy = pw/w, ph/h
    matrix = pdf.Matrix(sx, sy)
    colorspace = pdf.csGRAY if gray else pdf.csRGB
    # Compile once per sheet; reuse on every strip. Rotated pages use displayed rect.
    display = page.get_displaylist(annots=True)
    try:
        for j, y in enumerate(range(0,ph,rows),1):
            end = min(ph,y+rows)
            a, b = max(0,y-guard), min(ph,end+guard)
            # Inset at fractional pixel boundaries to avoid extra rows caused by
            # float roundoff. Discard the overlap; no interior rows are lost.
            clip = pdf.Rect(0, (a+0.15)/sy if a else 0, w, (b-0.15)/sy if b<ph else h)
            pix = display.get_pixmap(matrix=matrix, clip=clip, colorspace=colorspace, alpha=False)
            if pix.x != 0 or pix.width != pw or pix.y > y or pix.y+pix.height < end or pix.n != channels or pix.stride != row_bytes:
                raise ValueError(f'Band {j}: unexpected geometry ({pix.x},{pix.y},{pix.width},{pix.height}); expected width {pw}, rows {y} to {end}.')
            start = (y-pix.y)*row_bytes
            stop = start+(end-y)*row_bytes
            view = pix.samples_mv[start:stop]
            try:
                yield view
            finally:
                view.release()
                del view, pix
            if progress and total_bands>1 and (j==1 or j==total_bands or j%max(1,total_bands//10)==0):
                progress(f'    Bands {j}/{total_bands} | {100*end/ph:.0f}% of page')
    finally:
        del display


def rasterize(source, destination, dpi, level, gray, band_mib=8, progress=None, mode='AdaptiveLossless'):
    metrics = []
    adaptive = mode == 'AdaptiveLossless'
    with open_source(source) as doc, destination.open('xb') as handle:
        writer = (AdaptivePdfWriter if adaptive else ImagePdfWriter)(handle,doc.page_count)
        for i,page in enumerate(doc,1):
            w,h,pw,ph = preflight_page(page,dpi,gray)
            if progress:
                progress(f'  Page {i}/{doc.page_count} | {w*25.4/72:.1f} x {h*25.4/72:.1f} mm | {pw} x {ph} px | {dpi} DPI')
                if not adaptive and pw*ph*(1 if gray else 3)>=2**31:
                    progress('    WARNING: very large single image; some viewers may not display it.')
            bands = render_bands(page,w,h,pw,ph,gray,band_mib,progress,512 if adaptive else None)
            if adaptive:
                count,raw,stats = writer.add(w,h,pw,ph,bands,gray,level)
                if progress:
                    progress(f"    {stats['Images']} blocks | {stats['White']:,} white pixels omitted")
            else:
                count,raw = writer.add(w,h,pw,ph,bands,gray,level)
                stats = dict(Images=1,Gray=int(gray),Indexed=0,RGB=int(not gray),White=0)
            metrics.append((w,h,pw,ph,count,raw,stats))
            pdf.TOOLS.store_shrink(100)
            gc.collect()
        writer.finish()
    # Check page geometry, image streams, and placement without allocating a whole page.
    with open_source(destination) as check:
        if check.page_count != len(metrics):
            raise ValueError('Image PDF page count mismatch.')
        for page,(w,h,px,py,count,raw,stats) in zip(check,metrics):
            if abs(page.rect.width-w)>0.02 or abs(page.rect.height-h)>0.02:
                raise ValueError('Image PDF physical dimensions mismatch.')
            imgs = page.get_images(full=True)
            if page.get_fonts() or page.get_links():
                raise ValueError('Unexpected font or link in image PDF.')
            contents = b''.join(check.xref_stream(x) for x in page.get_contents())
            if adaptive:
                records = stats.pop('records')
                expected = stats.pop('content')
                found = {im[0]:im for im in imgs}
                if len(imgs)!=len(records) or len(found)!=len(records):
                    raise ValueError('Raster block count mismatch.')
                for n,iw,ih,digest in records:
                    im = found.get(n)
                    if im is None or im[2:4]!=(iw,ih) or im[8]!='FlateDecode':
                        raise ValueError('Raster block dimensions or compression mismatch.')
                    if hashlib.sha256(check.xref_stream_raw(n)).digest()!=digest:
                        raise ValueError('Raster block integrity mismatch.')
            else:
                if len(imgs)!=1 or imgs[0][2:4]!=(px,py) or imgs[0][8]!='FlateDecode':
                    raise ValueError('Page does not contain exactly one Flate image of the expected dimensions.')
                expected = f'q\n{w:.8f} 0 0 {h:.8f} 0 0 cm\n/Im0 Do\nQ\n'.encode('ascii')
            if contents!=expected:
                raise ValueError('Unexpected operators in image PDF.')
    return metrics


def process(root, dpi, level, gray, band_mib, antialias=8, mode='AdaptiveLossless'):
    pdf.TOOLS.set_aa_level(antialias)
    output = root / (PREFIX + dt.datetime.now().strftime('%Y%m%d_%H%M%S') + '_' + uuid.uuid4().hex[:6])
    output.mkdir()
    summary, order, pages_report = [], [], []
    issues = []
    log_path = output / 'Processing.log'
    with log_path.open('w', encoding='utf-8-sig', buffering=1) as log:
        def note(msg):
            msg = str(msg)
            print(msg, flush=True)
            log.write(f'{dt.datetime.now():%Y-%m-%d %H:%M:%S} {msg}\n')
        def scan_error(err):
            issues.append(str(err)); note(f'WARNING: {err}')
        def skip_link(p):
            try:
                return p.is_symlink() or (hasattr(p, 'is_junction') and p.is_junction())
            except OSError as e:
                scan_error(e); return True
        groups = []
        note(f'Root: {root}\nOutput: {output}\nDPI: {dpi} | Mode: {mode} | Flate level: {level} | Target band: {band_mib} MiB | Antialiasing: {antialias} | Color: {"Gray" if gray else "RGB"} | PyMuPDF: {pdf.VersionBind}')
        for dirname, dirs, files in os.walk(root, topdown=True, followlinks=False, onerror=scan_error):
            here = Path(dirname)
            kept = []
            for name in sorted(dirs, key=natural_key):
                if name.upper().startswith((PREFIX, '_PDF_RESULTADOS_')):
                    continue
                if skip_link(here/name):
                    scan_error(f'Folder link skipped: {here/name}')
                    continue
                kept.append(name)
            dirs[:] = kept
            pdfs = []
            for name in sorted(files, key=lambda n: (natural_key(n), n.casefold(), n)):
                p = here/name
                if p.suffix.lower() == '.pdf':
                    if skip_link(p):
                        scan_error(f'File link skipped: {p}')
                    else:
                        pdfs.append(p)
            if pdfs:
                groups.append((here, pdfs))
        note(f'Folders containing PDFs: {len(groups)}')
        for j, (folder, files) in enumerate(groups, 1):
            rel = folder.relative_to(root)
            dest = output / rel
            combined = dest / 'COMBINED.pdf'
            image = dest / f'IMAGE_{dpi}DPI.pdf'
            tmp_comb = dest / 'COMBINED.pdf.partial'
            tmp_image = dest / f'IMAGE_{dpi}DPI.pdf.partial'
            row = dict(Folder=str(rel), PDF_Files=len(files), DPI=dpi, Mode=mode, Compression="FlateDecode", Flate_Level=level, Band_MiB=band_mib, Antialiasing=antialias, Color='Gray' if gray else 'RGB', Status='ERROR_MERGE')
            summary.append(row)
            manifest = [dict(Folder=str(rel), Order=i, File=str(p)) for i,p in enumerate(files,1)]
            order.extend(manifest)
            phase = 'MERGE'
            note(f'\n[{j}/{len(groups)}] {rel}: {len(files)} PDF(s)')
            try:
                dest.mkdir(parents=True, exist_ok=True)
                total = 0
                sizes = []
                with pdf.open() as merged:
                    for path, item in zip(files, manifest):
                        with open_source(path) as src:
                            count = src.page_count
                            item.update(Pages=count, First_Page=total+1, Last_Page=total+count)
                            total += count
                            sizes.extend((p.rect.width,p.rect.height) for p in src)
                            if len(files) > 1:
                                merged.insert_pdf(src, links=True, annots=True, widgets=True)
                    row.update(Pages=total, Original_Bytes=sum(p.stat().st_size for p in files))
                    if len(files)==1:
                        shutil.copyfile(files[0], tmp_comb)
                    else:
                        merged.save(str(tmp_comb), garbage=3, deflate=True)
                with open_source(tmp_comb) as check:
                    if check.page_count != total or any(abs(p.rect.width-w)>0.02 or abs(p.rect.height-h)>0.02 for p,(w,h) in zip(check,sizes)):
                        raise ValueError('Merged PDF page count or dimensions mismatch.')
                os.replace(tmp_comb, combined)
                row.update(Combined_Bytes=combined.stat().st_size, Combined_PDF=str(combined))
                phase = 'IMAGE'
                metrics = rasterize(combined,tmp_image,dpi,level,gray,band_mib,note,mode)
                os.replace(tmp_image,image)
                for k,(w,h,px,py,bands,raw,stats) in enumerate(metrics,1):
                    pages_report.append(dict(Folder=str(rel), Page=k,Width_mm=format_number(w*25.4/72,4),Height_mm=format_number(h*25.4/72,4),Width_px=px,Height_px=py,Requested_DPI=dpi,Effective_DPI_X=format_number(px*72/w,4),Effective_DPI_Y=format_number(py*72/h,4),Bands=bands,Raw_Raster_Bytes=raw,Mode=mode,Compression="FlateDecode",Image_Blocks=stats['Images'],Gray_Blocks=stats['Gray'],Indexed_Blocks=stats['Indexed'],RGB_Blocks=stats['RGB'],Omitted_White_Pixels=stats['White'],Omitted_Pixels_Percent=format_number(100*stats['White']/(px*py),4)))
                reduction = 100*(1-image.stat().st_size/combined.stat().st_size)
                row.update(Image_Bytes=image.stat().st_size,Image_PDF=str(image),Reduction_Percent=format_number(reduction),Status='OK' if reduction>0 else 'OK_IMAGE_LARGER',Note='' if reduction>0 else 'Image PDF is the same size as or larger than the combined PDF. Both versions retained.')
                note(f'  Completed: {total} pages | {combined.stat().st_size/1048576:.2f} MiB combined | {image.stat().st_size/1048576:.2f} MiB image | reduction {reduction:.2f}%')
            except Exception as e:
                row.update(Status='ERROR_'+phase, Note=f'{type(e).__name__}: {e}')
                note(f'  ERROR {phase}: {e}')
            finally:
                for p in (tmp_comb,tmp_image):
                    try:
                        p.unlink(missing_ok=True)
                    except OSError as e:
                        scan_error(e)
                gc.collect()
                atomic_csv(output/'Summary.csv',SUMMARY,summary)
                atomic_csv(output/'PDF_Order.csv',ORDER,order)
                atomic_csv(output/'Page_DPI.csv',PAGE_FIELDS,pages_report)
        if not groups:
            atomic_csv(output/'Summary.csv',SUMMARY,summary)
            atomic_csv(output/'PDF_Order.csv',ORDER,order)
            atomic_csv(output/'Page_DPI.csv',PAGE_FIELDS,pages_report)
        failures = sum(r['Status'].startswith('ERROR') for r in summary)
        note(f'\nRESULT: {len(groups)-failures}/{len(groups)} groups completed | failures: {failures} | scan warnings: {len(issues)}')
        note(f'Results: {output}')
    return 2 if failures or issues else 0


def main():
    # UTF-8 for redirected output; replacement fallback for legacy Windows consoles.
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(errors='backslashreplace')
    p = argparse.ArgumentParser()
    p.add_argument('--root', required=True, type=Path)
    p.add_argument('--dpi', type=int, default=100)
    p.add_argument('--level', type=int, default=9)
    p.add_argument('--band-mib', type=int, default=8)
    p.add_argument('--antialias', type=int, choices=(0,2,4,6,8), default=8)
    p.add_argument('--gray', action='store_true')
    p.add_argument('--mode', choices=('AdaptiveLossless','Standard'), default='AdaptiveLossless')
    args = p.parse_args()
    if not DPI_MIN <= args.dpi <= DPI_MAX:
        p.error('DPI must be between 40 and 1200.')
    if not 1 <= args.level <= 9 or not 2 <= args.band_mib <= 64:
        p.error('Flate level must be 1 to 9; band size must be 2 to 64 MiB.')
    root = args.root.resolve(strict=True)
    if not root.is_dir():
        p.error('The root must be a directory.')
    return process(root,args.dpi,args.level,args.gray,args.band_mib,args.antialias,args.mode)

if __name__ == '__main__':
    sys.exit(main())
'@

try {
    Write-Host "`n=== PDF RASTER COMPACT - PORTABLE ===" -ForegroundColor Cyan
    if (-not $Root) { $Root = Select-RootFolder }
    if (-not $Root) { Write-Host 'Operation cancelled.'; return }
    $rootDir = Get-Item -LiteralPath $Root -Force -ErrorAction Stop
    if (-not $rootDir.PSIsContainer -or $rootDir -isnot [IO.DirectoryInfo]) { throw 'Select a file system folder.' }
    $rootFull = $rootDir.FullName
    if ($rootFull.EndsWith('\')) { $rootFull = Join-Path $rootFull '.' }
    Write-Host "Folder: $rootFull"
    Write-Host "Offline mode: $(if ($Offline) {'enabled'} else {'optional download with confirmation'})."
    Write-Host "Image PDF: $Dpi DPI, mode $Mode, Flate level $CompressionLevel, antialiasing $AntiAlias, $(if ($Gray) {'grayscale'} else {'RGB'})."
    Write-Host "Rendering in bands of approximately up to $BandMiB MiB of pixels (adjusted for available RAM)."
    if ($Mode -eq 'AdaptiveLossless') { Write-Host 'Adaptive lossless blocks: pure white omitted; grayscale and exact palettes where possible.' }
    else { Write-Host 'Standard mode: one image per page.' }
    if ($AntiAlias -lt 8) { Write-Host 'WARNING: lower antialiasing may change the appearance of fine lines and text.' -ForegroundColor Yellow }
    if ($Dpi -ge 400) { Write-Host 'WARNING: large sheets at high DPI may produce large files and require substantial PDF viewer memory. DPI will not be reduced automatically.' -ForegroundColor Yellow }
    $python = Resolve-PdfEngine
    $work = Join-Path ([IO.Path]::GetTempPath()) ('PDFsPortable_' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($work)
    try {
        $engineFile = Join-Path $work 'process.py'
        [IO.File]::WriteAllText($engineFile,$engine,$utf8NoBom)
        $argsList = @('-X','utf8','-u',$engineFile,'--root',$rootFull,'--dpi',([string]$Dpi),'--level',([string]$CompressionLevel),'--band-mib',([string]$BandMiB),'--antialias',([string]$AntiAlias),'--mode',$Mode)
        if ($Gray) { $argsList += '--gray' }
        # Console feedback in real time; no external PDF data transfer.
        & $python @argsList
        $code = $LASTEXITCODE
        if ($code -eq 2) { Write-Host 'Completed with issues. See Summary.csv and Processing.log.' -ForegroundColor Yellow }
        elseif ($code -ne 0) { throw "Processing interrupted (exit code $code). Original files were not modified." }
        else { Write-Host 'Processing complete. Check the readability of rasterized pages.' -ForegroundColor Green }
    }
    finally { if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force } }
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'If portable component downloads or execution are blocked, consult your IT department.' -ForegroundColor Yellow
    throw
}
