
param(
    [string]$Name = 'COM3',
    [int]$Rate = 115200,
    [int]$Port = 7878
)

$BaudRates = @(
    $Rate,
    9600,
    19200,
    38400,
    57600,
    230400,
    460800,
    921600,
    1200,
    2400,
    4800
) | Select-Object -Unique

$serial = [IO.Ports.SerialPort]::new(
    $Name, $Rate, 'None', 8, 'One'
)

$serial.ReadTimeout = 100
$serial.WriteTimeout = 1000
$serial.NewLine = "`r`n"

$server = [Net.Sockets.TcpListener]::new(
    [Net.IPAddress]::Loopback, $Port
)

$client = $null
$stream = $null

function Close-Client {
    if ($null -ne $script:stream) {
        try {
            $script:stream.Dispose()
        }
        catch {}

        $script:stream = $null
    }

    if ($null -ne $script:client) {
        try {
            $script:client.Close()
            $script:client.Dispose()
        }
        catch {}

        $script:client = $null
    }
}

try {
    $existing = Get-NetTCPConnection `
        -LocalPort $Port `
        -State Listen `
        -ErrorAction SilentlyContinue

    if ($existing) {
        throw "TCP port $Port is already occupied."
    }

    $server.Start()

    Write-Host "ZEPHYRON SERIAL BRIDGE"
    Write-Host "Serial: $Name"
    Write-Host "TCP: 127.0.0.1:$Port"
    Write-Host "Press Ctrl+C to stop."

    while ($true) {

        if (-not $serial.IsOpen) {

            $availablePorts = [IO.Ports.SerialPort]::GetPortNames()

            if ($Name -notin $availablePorts) {
                Write-Host (
                    "Waiting for $Name... Available ports: " +
                    ($availablePorts -join ', ')
                )

                Start-Sleep -Seconds 2
                continue
            }

            $connected = $false

            Write-Host "Starting baud-rate discovery..."

            while (-not $connected) {

                $availablePorts = [IO.Ports.SerialPort]::GetPortNames()

                if ($Name -notin $availablePorts) {
                    Write-Host "$Name disconnected. Waiting..."
                    break
                }

                foreach ($candidate in $BaudRates) {

                    Write-Host "Trying $Name at $candidate baud..."

                    try {
                        if ($serial.IsOpen) {
                            $serial.Close()
                        }

                        $serial.BaudRate = $candidate
                        $serial.Open()

                        $serial.DiscardInBuffer()
                        $serial.DiscardOutBuffer()

                        $serial.Write("AT`r`n")

                        $response = ""
                        $deadline = [DateTime]::UtcNow.AddSeconds(2)

                        while ([DateTime]::UtcNow -lt $deadline) {

                            if ($serial.BytesToRead -gt 0) {

                                $response += $serial.ReadExisting()

                                if (
                                    $response -match
                                    '(?im)(?:^|[\r\n])\s*OK\s*(?:[\r\n]|$)'
                                ) {
                                    $connected = $true
                                    $Rate = $candidate

                                    Write-Host "Device connected."
                                    Write-Host "Port: $Name"
                                    Write-Host "Baud: $Rate"
                                    Write-Host "Response: $($response.Trim())"

                                    break
                                }

                                if (
                                    $response -match
                                    '(?im)(?:^|[\r\n])\s*ERROR\s*(?:[\r\n]|$)'
                                ) {
                                    break
                                }
                            }

                            Start-Sleep -Milliseconds 25
                        }

                        if (-not $connected) {
                            $serial.Close()
                        }
                    }
                    catch {
                        Write-Host (
                            "Baud $candidate failed: " +
                            $_.Exception.Message
                        )

                        if ($serial.IsOpen) {
                            try {
                                $serial.Close()
                            }
                            catch {}
                        }

                        if (
                            $Name -notin
                            [IO.Ports.SerialPort]::GetPortNames()
                        ) {
                            break
                        }
                    }

                    if ($connected) {
                        break
                    }
                }

                if (-not $connected) {

                    if (
                        $Name -notin
                        [IO.Ports.SerialPort]::GetPortNames()
                    ) {
                        Write-Host "$Name unavailable. Waiting for reconnection..."
                        break
                    }

                    Write-Host "No response. Restarting scan..."
                    Start-Sleep -Seconds 1
                }
            }

            if (-not $connected) {
                continue
            }
        }

        if ($null -eq $client) {

            if ($server.Pending()) {

                try {
                    $client = $server.AcceptTcpClient()
                    $client.NoDelay = $true
                    $stream = $client.GetStream()

                    Write-Host "Application connected."
                }
                catch {
                    Write-Host "TCP error: $($_.Exception.Message)"
                    Close-Client
                    Start-Sleep -Milliseconds 500
                    continue
                }
            }
            else {
                Start-Sleep -Milliseconds 25
                continue
            }
        }

        try {

            if ($client.Client.Poll(0, 'SelectRead')) {

                if ($client.Available -eq 0) {
                    throw "TCP client disconnected."
                }

                $buffer = [byte[]]::new(4096)

                $count = $stream.Read(
                    $buffer, 0, $buffer.Length
                )

                if ($count -eq 0) {
                    throw "TCP stream closed."
                }

                $serial.Write($buffer, 0, $count)

                Write-Host (
                    '> ' +
                    [Text.Encoding]::UTF8.GetString(
                        $buffer, 0, $count
                    ).Trim()
                )
            }

            if ($serial.BytesToRead -gt 0) {

                $buffer = [byte[]]::new(4096)

                $count = $serial.Read(
                    $buffer, 0, $buffer.Length
                )

                if ($count -gt 0) {

                    $stream.Write(
                        $buffer, 0, $count
                    )

                    Write-Host (
                        '< ' +
                        [Text.Encoding]::UTF8.GetString(
                            $buffer, 0, $count
                        ).Trim()
                    )
                }
            }

            Start-Sleep -Milliseconds 5
        }
        catch {
            Write-Host "Connection error: $($_.Exception.Message)"

            Close-Client

            if ($serial.IsOpen) {
                try {
                    $serial.Close()
                }
                catch {}
            }

            Write-Host "Restarting connection discovery..."
            Start-Sleep -Milliseconds 500
        }
    }
}
finally {
    Write-Host "Shutting down..."

    Close-Client

    if ($null -ne $server) {
        try {
            $server.Stop()
        }
        catch {}
    }

    if ($null -ne $serial) {

        if ($serial.IsOpen) {
            try {
                $serial.Close()
            }
            catch {}
        }

        $serial.Dispose()
    }

    Write-Host "Shutdown complete."
}
