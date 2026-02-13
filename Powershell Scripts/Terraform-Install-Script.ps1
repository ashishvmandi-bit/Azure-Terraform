# Terraform-Installer-GUI.ps1
# PowerShell GUI installer/uninstaller for Terraform v1.14.5
# Run as Administrator to update Machine PATH; otherwise it updates User PATH.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.Net.Http

# --- Configuration ---
$TerraformVersion = "1.14.5"
$InstallPath = "C:\Terraform"
$ZipName = "terraform.zip"

# --- Helper functions (approved verbs) ---
function Test-IsAdministrator {
    $current = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($current)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-Architecture {
    if ([System.Environment]::Is64BitOperatingSystem) { return "amd64" } else { return "386" }
}

function Get-DownloadUrl {
    param(
        [string]$Version,
        [string]$Arch
    )
    return "https://releases.hashicorp.com/terraform/$Version/terraform_${Version}_windows_${Arch}.zip"
}

function Add-PathEntry {
    param(
        [string]$PathToAdd,
        [ValidateSet("Machine","User")][string]$Scope
    )
    try {
        $envPath = [System.Environment]::GetEnvironmentVariable("Path", $Scope)
        if (-not $envPath) { $envPath = "" }
        if ($envPath -notlike "*$PathToAdd*") {
            $newPath = if ($envPath -eq "") { $PathToAdd } else { "$envPath;$PathToAdd" }
            [System.Environment]::SetEnvironmentVariable("Path", $newPath, $Scope)
        }
        return $true
    } catch {
        return $false
    }
}

function Remove-PathEntry {
    param(
        [string]$PathToRemove,
        [ValidateSet("Machine","User")][string]$Scope
    )
    try {
        $envPath = [System.Environment]::GetEnvironmentVariable("Path", $Scope)
        if (-not $envPath) { return $true }
        $parts = $envPath.Split(";") | Where-Object { $_ -and ($_ -ne $PathToRemove) }
        $newPath = $parts -join ";"
        [System.Environment]::SetEnvironmentVariable("Path", $newPath, $Scope)
        return $true
    } catch {
        return $false
    }
}

function  Download_FileWithProgress {
    param(
        [string]$Url,
        [string]$DestinationFile,
        [System.Windows.Forms.ProgressBar]$ProgressBar,
        [System.Windows.Forms.Label]$StatusLabel
    )

    try {
        $handler = New-Object System.Net.Http.HttpClientHandler
        $handler.AllowAutoRedirect = $true
        $client = New-Object System.Net.Http.HttpClient($handler)
        $request = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Get, $Url)
        $response = $client.SendAsync($request, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).Result
        $response.EnsureSuccessStatusCode()

        $totalBytes = $response.Content.Headers.ContentLength
        if (-not $totalBytes) { $totalBytes = 0 }

        $stream = $response.Content.ReadAsStreamAsync().Result
        $fileStream = [System.IO.File]::Open($DestinationFile, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)

        $buffer = New-Object byte[] 81920
        $bytesRead = 0
        $totalRead = 0
        while (($bytesRead = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $fileStream.Write($buffer, 0, $bytesRead)
            $totalRead += $bytesRead

            if ($totalBytes -gt 0) {
                $percent = [int](($totalRead / $totalBytes) * 100)
                if ($percent -lt 0) { $percent = 0 }
                if ($percent -gt 100) { $percent = 100 }
                try {
                    $ProgressBar.Value = $percent
                    $mb = [Math]::Round($totalRead / 1MB, 2)
                    $StatusLabel.Text = "Status: Downloading... $percent% ($mb MB)"
                    [System.Windows.Forms.Application]::DoEvents()
                } catch {}
            } else {
                # Unknown total size: show bytes downloaded
                $mb = [Math]::Round($totalRead / 1MB, 2)
                try {
                    $StatusLabel.Text = "Status: Downloading... $mb MB"
                    [System.Windows.Forms.Application]::DoEvents()
                } catch {}
            }
        }

        $fileStream.Close()
        $stream.Close()
        $client.Dispose()
        return $true
    } catch {
        try { $client.Dispose() } catch {}
        throw $_
    }
}

# --- Build UI ---
$form = New-Object System.Windows.Forms.Form
$form.Text = "Terraform Installer / Uninstaller"
$form.Size = New-Object System.Drawing.Size(520,260)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false

$labelTitle = New-Object System.Windows.Forms.Label
$labelTitle.Text = "Manage Terraform v$TerraformVersion"
$labelTitle.Font = New-Object System.Drawing.Font("Segoe UI",12,[System.Drawing.FontStyle]::Bold)
$labelTitle.AutoSize = $true
$labelTitle.Location = New-Object System.Drawing.Point(20,15)
$form.Controls.Add($labelTitle)

$labelInfo = New-Object System.Windows.Forms.Label
$labelInfo.Text = "Install path: $InstallPath"
$labelInfo.AutoSize = $true
$labelInfo.Location = New-Object System.Drawing.Point(22,50)
$form.Controls.Add($labelInfo)

$progressBar = New-Object System.Windows.Forms.ProgressBar
$progressBar.Location = New-Object System.Drawing.Point(22,80)
$progressBar.Size = New-Object System.Drawing.Size(460,25)
$progressBar.Style = 'Continuous'
$form.Controls.Add($progressBar)

$status = New-Object System.Windows.Forms.Label
$status.Text = "Status: Waiting"
$status.AutoSize = $true
$status.Location = New-Object System.Drawing.Point(22,115)
$form.Controls.Add($status)

$installBtn = New-Object System.Windows.Forms.Button
$installBtn.Text = "Install Terraform"
$installBtn.Location = New-Object System.Drawing.Point(22,150)
$installBtn.Size = New-Object System.Drawing.Size(200,36)
$form.Controls.Add($installBtn)

$uninstallBtn = New-Object System.Windows.Forms.Button
$uninstallBtn.Text = "Uninstall Terraform"
$uninstallBtn.Location = New-Object System.Drawing.Point(282,150)
$uninstallBtn.Size = New-Object System.Drawing.Size(200,36)
$form.Controls.Add($uninstallBtn)

# Disable close while operations running
$operationRunning = $false

# --- Install logic ---
$installBtn.Add_Click({
    if ($operationRunning) { return }
    $operationRunning = $true
    $installBtn.Enabled = $false
    $uninstallBtn.Enabled = $false
    $progressBar.Value = 0
    $status.Text = "Status: Preparing download..."

    $arch = Get-Architecture
    $url = Get-DownloadUrl -Version $TerraformVersion -Arch $arch
    $zipPath = Join-Path -Path $InstallPath -ChildPath $ZipName

    try {
        if (-not (Test-Path -Path $InstallPath)) {
            New-Item -ItemType Directory -Path $InstallPath -Force | Out-Null
        }

        $status.Text = "Status: Downloading Terraform v$TerraformVersion..."
        $success = $false
        try {
            $success =  Download_FileWithProgress -Url $url -DestinationFile $zipPath -ProgressBar $progressBar -StatusLabel $status
        } catch {
            throw $_
        }

        if (-not $success) { throw "Download failed." }

        # Extract
        $status.Text = "Status: Extracting files..."
        try {
            if (Test-Path -Path (Join-Path $InstallPath "terraform.exe")) {
                Remove-Item -Path (Join-Path $InstallPath "terraform.exe") -Force -ErrorAction SilentlyContinue
            }
        } catch {}

        [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $InstallPath)
        Remove-Item -Path $zipPath -Force -ErrorAction SilentlyContinue

        # Update PATH
        $status.Text = "Status: Updating PATH..."
        $isAdmin = Test-IsAdministrator
        if ($isAdmin) {
            if (-not (Add-PathEntry -PathToAdd $InstallPath -Scope "Machine")) {
                Add-PathEntry -PathToAdd $InstallPath -Scope "User" | Out-Null
                [System.Windows.Forms.MessageBox]::Show("Installed but failed to update Machine PATH. User PATH updated instead.","Notice",[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            }
        } else {
            if (-not (Add-PathEntry -PathToAdd $InstallPath -Scope "User")) {
                [System.Windows.Forms.MessageBox]::Show("Installed but failed to update User PATH. Run the installer as Administrator to update Machine PATH.","Warning",[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            }
        }

        $progressBar.Value = 100
        $status.Text = "Status: Installation complete."
        [System.Windows.Forms.MessageBox]::Show("Terraform v$TerraformVersion installed at $InstallPath.`nRestart your terminal and run 'terraform -version' to verify.","Success",[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    } catch {
        $err = $_.Exception.Message
        [System.Windows.Forms.MessageBox]::Show("Installation failed: $err","Error",[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        $status.Text = "Status: Error during installation."
    } finally {
        $installBtn.Enabled = $true
        $uninstallBtn.Enabled = $true
        $operationRunning = $false
    }
})

# --- Uninstall logic ---
$uninstallBtn.Add_Click({
    if ($operationRunning) { return }
    $operationRunning = $true
    $installBtn.Enabled = $false
    $uninstallBtn.Enabled = $false
    $status.Text = "Status: Preparing uninstall..."

    try {
        if (-not (Test-Path -Path $InstallPath)) {
            [System.Windows.Forms.MessageBox]::Show("No Terraform installation found at $InstallPath","Info",[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            $status.Text = "Status: Nothing to uninstall."
            return
        }

        $confirm = [System.Windows.Forms.MessageBox]::Show("This will remove $InstallPath and attempt to clean PATH. Continue?","Confirm Uninstall",[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Question)
        if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) {
            $status.Text = "Status: Uninstall cancelled."
            return
        }

        $status.Text = "Status: Removing files..."
        Remove-Item -Path $InstallPath -Recurse -Force -ErrorAction Stop

        $status.Text = "Status: Cleaning PATH..."
        $isAdmin = Test-IsAdministrator
        Remove-PathEntry -PathToRemove $InstallPath -Scope "User" | Out-Null
        if ($isAdmin) {
            Remove-PathEntry -PathToRemove $InstallPath -Scope "Machine" | Out-Null
        } else {
            $machinePath = [System.Environment]::GetEnvironmentVariable("Path", "Machine")
            if ($machinePath -and $machinePath -like "*$InstallPath*") {
                [System.Windows.Forms.MessageBox]::Show("Files removed. The installer could not remove the path from Machine PATH because it is not running as Administrator. Run the script as Administrator to clean Machine PATH.","Notice",[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            }
        }

        $status.Text = "Status: Uninstall complete."
        [System.Windows.Forms.MessageBox]::Show("Terraform removed and PATH cleaned where possible.","Uninstalled",[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    } catch {
        $err = $_.Exception.Message
        [System.Windows.Forms.MessageBox]::Show("Uninstall failed: $err","Error",[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        $status.Text = "Status: Error during uninstall."
    } finally {
        $installBtn.Enabled = $true
        $uninstallBtn.Enabled = $true
        $operationRunning = $false
    }
})

# Prevent closing while operation running
$form.Add_FormClosing({
    param($senderObj,$e)
    if ($operationRunning) {
        $e.Cancel = $true
        [System.Windows.Forms.MessageBox]::Show("An operation is in progress. Please wait until it completes.","Please wait",[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    }
})

# Show the form
[System.Windows.Forms.Application]::EnableVisualStyles()
$form.Topmost = $true
$form.ShowDialog() | Out-Null