# Run in an Administrator PowerShell window to fix LineageOS 05C6:90DB / 22D9:2765 WinUSB ADB on Windows 11.
# LineageOS advertises MSFT100 WinUSB without DeviceInterfaceGUIDs, so adb.exe ignores the interface until the GUID is added.
$adbGuid = "{F72FE0D4-CBCB-407D-8814-9ED673D0DD6B}"
$targets = Get-PnpDevice | Where-Object {
    $_.InstanceId -match "^USB\\VID_(05C6&PID_90DB&MI_05|22D9&PID_2765&MI_01)\\"
}

if (-not $targets) {
    Write-Warning "No matching OnePlus 7T ADB WinUSB interfaces found."
    exit 1
}

foreach ($dev in $targets) {
    $regPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($dev.InstanceId)\Device Parameters"
    if (Test-Path $regPath) {
        Write-Host "Setting DeviceInterfaceGUIDs on $($dev.InstanceId) ..."
        New-ItemProperty -Path $regPath -Name "DeviceInterfaceGUIDs" -PropertyType MultiString -Value @($adbGuid) -Force | Out-Null
        if ($dev.Present) {
            Write-Host "Restarting device $($dev.InstanceId) ..."
            pnputil /restart-device "$($dev.InstanceId)"
        }
    }
}
Write-Host "Done! Now run: .\00-platform-tools\adb.exe devices -l"
