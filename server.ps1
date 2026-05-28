param(
  [int]$Port = 4192
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$EnvPath = Join-Path $Root ".env"

if (Test-Path $EnvPath) {
  Get-Content $EnvPath | ForEach-Object {
    $Line = $_.Trim()
    if (-not $Line -or $Line.StartsWith("#") -or -not $Line.Contains("=")) {
      return
    }

    $Parts = $Line.Split("=", 2)
    $Name = $Parts[0].Trim()
    $Value = $Parts[1].Trim().Trim("'").Trim('"')

    if ($Name -and -not [Environment]::GetEnvironmentVariable($Name, "Process")) {
      [Environment]::SetEnvironmentVariable($Name, $Value, "Process")
    }
  }
}

$MimeTypes = @{
  ".html" = "text/html; charset=utf-8"
  ".css" = "text/css; charset=utf-8"
  ".js" = "text/javascript; charset=utf-8"
  ".json" = "application/json; charset=utf-8"
  ".png" = "image/png"
  ".jpg" = "image/jpeg"
  ".jpeg" = "image/jpeg"
  ".webp" = "image/webp"
  ".svg" = "image/svg+xml"
}

function Write-Response {
  param(
    [System.Net.Sockets.NetworkStream]$Stream,
    [int]$StatusCode,
    [string]$Reason,
    [string]$ContentType,
    [byte[]]$Body
  )

  $Header = "HTTP/1.1 $StatusCode $Reason`r`nContent-Type: $ContentType`r`nContent-Length: $($Body.Length)`r`nConnection: close`r`n`r`n"
  $HeaderBytes = [System.Text.Encoding]::ASCII.GetBytes($Header)
  $Stream.Write($HeaderBytes, 0, $HeaderBytes.Length)
  if ($Body.Length -gt 0) {
    $Stream.Write($Body, 0, $Body.Length)
  }
}

function Write-Json {
  param(
    [System.Net.Sockets.NetworkStream]$Stream,
    [int]$StatusCode,
    [object]$Payload
  )

  $Reason = switch ($StatusCode) {
    200 { "OK" }
    400 { "Bad Request" }
    403 { "Forbidden" }
    404 { "Not Found" }
    405 { "Method Not Allowed" }
    500 { "Internal Server Error" }
    default { "Bad Gateway" }
  }

  $Json = $Payload | ConvertTo-Json -Depth 10
  $Bytes = [System.Text.Encoding]::UTF8.GetBytes($Json)
  Write-Response $Stream $StatusCode $Reason "application/json; charset=utf-8" $Bytes
}

function Handle-Chat {
  param(
    [System.Net.Sockets.NetworkStream]$Stream,
    [string]$BodyText
  )

  $ApiKey = [Environment]::GetEnvironmentVariable("CEREBRAS_API_KEY", "Process")
  if (-not $ApiKey) {
    Write-Json $Stream 500 @{ error = "Falta CEREBRAS_API_KEY en .env." }
    return
  }

  try {
    $Body = if ($BodyText) { $BodyText | ConvertFrom-Json } else { @{} }
  } catch {
    Write-Json $Stream 400 @{ error = "JSON invalido." }
    return
  }

  $Messages = @()
  if ($Body.messages) {
    $Messages = @(@($Body.messages) |
      Where-Object { $_.role -in @("user", "assistant") -and $_.content -is [string] } |
      Select-Object -Last 12 |
      ForEach-Object {
        [pscustomobject]@{
          role = $_.role
          content = $_.content.Substring(0, [Math]::Min($_.content.Length, 4000))
        }
      })
  }

  if (-not $Messages.Count -or $Messages[-1].role -ne "user") {
    Write-Json $Stream 400 @{ error = "Mandame un mensaje para responder." }
    return
  }

  while ($Messages.Count -and $Messages[0].role -ne "user") {
    $Messages = @($Messages | Select-Object -Skip 1)
  }

  if (-not $Messages.Count) {
    Write-Json $Stream 400 @{ error = "Mandame un mensaje para responder." }
    return
  }

  $NormalizedMessages = @()
  foreach ($Message in $Messages) {
    $Content = $Message.content.Trim()
    if (-not $Content) {
      continue
    }

    if ($NormalizedMessages.Count -and $NormalizedMessages[-1].role -eq $Message.role) {
      $NormalizedMessages[-1].content = "$($NormalizedMessages[-1].content)`n`n$Content"
    } else {
      $NormalizedMessages += [pscustomobject]@{
        role = $Message.role
        content = $Content
      }
    }
  }

  $Messages = $NormalizedMessages
  if (-not $Messages.Count -or $Messages[-1].role -ne "user") {
    Write-Json $Stream 400 @{ error = "Mandame un mensaje nuevo para responder." }
    return
  }

  $LastUserMessage = $Messages[-1].content
  $Messages = @([pscustomobject]@{
    role = "user"
    content = $LastUserMessage
  })

  $FashionPattern = "(?i)\b(moda|look|outfit|ropa|vestir|vestirme|estilo|estetica|estética|zapatilla|zapatillas|zapato|zapatos|botas|remera|camiseta|camisa|pantalon|pantalón|jean|jeans|buzo|sweater|sueter|suéter|campera|chaqueta|abrigo|blazer|falda|vestido|accesorio|accesorios|gafas|lentes|reloj|cadena|collar|bolso|cartera|gorra|color|colores|combinar|combinacion|combinación|starboy|old money|clean girl|office siren|dark academia|gorpcore|y2k|mercado libre|producto|productos)\b"
  if ($LastUserMessage -notmatch $FashionPattern) {
    Write-Json $Stream 200 @{
      content = "Solo puedo ayudarte con moda, outfits, estilos, prendas, accesorios y combinaciones de productos. Pasame una idea de look o una prenda y lo armamos."
    }
    return
  }

  $CatalogObjects = @()
  $CatalogItems = @()
  if ($Body.catalog) {
    [array]$CatalogObjects = @($Body.catalog)
    if ($CatalogObjects.Count -gt 5) {
      $CatalogObjects = @($CatalogObjects[0..4])
    }
    $CatalogItems = @($CatalogObjects) |
      ForEach-Object {
        $Name = if ($_.name) { $_.name.ToString().Substring(0, [Math]::Min(80, $_.name.ToString().Length)) } else { "Producto sin nombre" }
        $Category = if ($_.category) { $_.category.ToString() } else { "Sin categoria" }
        $Tags = if ($_.tags) { (@($_.tags) | Where-Object { $_ -ne $null } | Select-Object -First 4 | ForEach-Object { $_.ToString() }) -join ", " } else { "Sin tags" }
        $Description = if ($_.description) { ($_.description -replace '\s+', ' ').Trim().Substring(0, [Math]::Min(140, ($_.description -replace '\s+', ' ').Trim().Length)) } else { "Sin descripcion" }
        $SourceUrl = if ($_.sourceUrl) { $_.sourceUrl.ToString() } else { "Sin link" }
        $Scores = if ($_.scores) {
          ($_.scores.PSObject.Properties | ForEach-Object { "$($_.Name): $($_.Value)" }) -join ", "
        } else {
          "Sin scores"
        }

        "- $Name | Categoria: $Category | Tags: $Tags | Descripcion: $Description | Scores: $Scores | Link: $SourceUrl"
      }
  }

  $CatalogContext = if ($CatalogItems.Count) {
    "Catalogo disponible en la pagina:`n$($CatalogItems -join "`n")"
  } else {
    "No hay catalogo disponible en la pagina."
  }

  $CatalogNames = if ($CatalogObjects.Count) {
    "Productos exactos del catálogo para usar primero: " + (($CatalogObjects | ForEach-Object { $_.name.ToString() }) -join "; ")
  } else {
    "No hay productos exactos del catálogo para usar primero."
  }

  $MatchedCatalog = @()
  if ($CatalogObjects.Count -gt 0) {
    [string[]]$QueryTerms = @($LastUserMessage.ToLowerInvariant() -split '[^a-záéíóúüñ0-9]+') |
      Where-Object { $_ -and $_.Length -ge 3 } |
      Select-Object -Unique

    foreach ($Product in $CatalogObjects) {
      $Text = ("$($Product.name) $($Product.category) $($Product.description) " + (@($Product.tags) -join ' ')).ToLowerInvariant()
      foreach ($Term in $QueryTerms) {
        if ($Text -like "*$Term*") {
          $MatchedCatalog += [pscustomobject]$Product
          break
        }
      }
    }

    $MatchedCatalog = @($MatchedCatalog | Select-Object -First 3)
  }

  if ($MatchedCatalog.Count -gt 0) {
    $PrimaryProduct = if ($MatchedCatalog[0].name) { $MatchedCatalog[0].name.ToString() } else { 'un producto de tu página' }
    $PrimaryCategory = if ($MatchedCatalog[0].category) { $MatchedCatalog[0].category.ToString() } else { '' }
    $SuggestedLook = if ($PrimaryCategory -match 'Zapatos') { 'combiná esa pieza con un blazer negro, pantalón de vestir y una camisa blanca.' } else { 'combiná esa pieza con una prenda base neutra y un accesorio simple.' }
    Write-Json $Stream 200 @{
      content = "Te recomiendo empezar por $PrimaryProduct de tu página. $SuggestedLook Si querés, puedo afinar el look con un estilo más formal o más urbano."
    }
    return
  }

  $SystemMessage = @{
    role = "system"
    content = "Sos un asistente de moda que prioriza siempre los productos del catálogo de esta página. Revisa esta lista antes de responder: $CatalogNames. Si hay un producto del catálogo que encaja con la consulta, debes mencionar al menos uno de esos nombres exactos y usarlo como base de la recomendación. Solo si no hay ninguna coincidencia clara en el catálogo, entonces puedes sugerir prendas o estilos externos como alternativa. Nunca inventes precios, stock, talle ni disponibilidad. Responde en español, claro y breve, sin markdown. No salgas del tema moda.`n`n$CatalogContext"
  }

  $Payload = New-CerebrasPayload $SystemMessage $Messages

  try {
    $Result = Invoke-CerebrasChat $ApiKey $Payload

    $Content = $Result.choices[0].message.content
    if (-not $Content) {
      $Content = "No recibi texto de respuesta."
    }

    Write-Json $Stream 200 @{ content = $Content }
  } catch {
    $StatusCode = $null
    if ($_.Exception.Response) {
      try {
        $StatusCode = [int]$_.Exception.Response.StatusCode
      } catch {}
    }

    if ($StatusCode -eq 400) {
      try {
        $RetryMessages = @([pscustomobject]@{
          role = "user"
          content = $LastUserMessage
        })
        $FallbackSystemMessage = @{
          role = "system"
          content = "Sos un asistente de moda breve y claro. Prioriza siempre el catálogo de la página. Si hay productos del catálogo que encajan, mencionalos primero y úsalos como base de tu recomendación. Solo si no hay coincidencia clara en el catálogo, entonces sugiere opciones externas. No inventes precios, talles ni stock."
        }
        $RetryPayload = New-CerebrasPayload $FallbackSystemMessage $RetryMessages
        $RetryResult = Invoke-CerebrasChat $ApiKey $RetryPayload
        $RetryContent = $RetryResult.choices[0].message.content
        if (-not $RetryContent) {
          $RetryContent = "No recibi texto de respuesta."
        }
        Write-Json $Stream 200 @{ content = $RetryContent }
        return
      } catch {}
    }

    $Message = $_.Exception.Message
    if (-not $Message) {
      $Message = "Cerebras no pudo responder."
    }

    if ($_.Exception.Response) {
      try {
        $ErrorStream = $_.Exception.Response.GetResponseStream()
        $ErrorReader = [System.IO.StreamReader]::new($ErrorStream, [System.Text.Encoding]::UTF8)
        $ErrorText = $ErrorReader.ReadToEnd()
        $ErrorReader.Close()
        if ($ErrorText) {
          $ErrorPayload = $ErrorText | ConvertFrom-Json
          if ($ErrorPayload.error.message) {
            $Message = $ErrorPayload.error.message
          } else {
            $Message = $ErrorText
          }
        }
      } catch {}
    }

    if ($_.ErrorDetails.Message) {
      try {
        $ErrorPayload = $_.ErrorDetails.Message | ConvertFrom-Json
        if ($ErrorPayload.error.message) {
          $Message = $ErrorPayload.error.message
        }
      } catch {
        $Message = $_.ErrorDetails.Message
      }
    }

    Write-Json $Stream 502 @{ error = $Message }
  }
}

function New-CerebrasPayload {
  param(
    [object]$SystemMessage,
    [object[]]$Messages
  )

  return @{
    model = "gpt-oss-120b"
    max_tokens = 350
    temperature = 0.4
    top_p = 1
    stream = $false
    messages = @($SystemMessage) + $Messages
  } | ConvertTo-Json -Depth 10
}

function Invoke-CerebrasChat {
  param(
    [string]$ApiKey,
    [string]$Payload
  )

  return Invoke-RestMethod `
    -Uri "https://api.cerebras.ai/v1/chat/completions" `
    -Method Post `
    -Headers @{ Authorization = "Bearer $ApiKey" } `
    -ContentType "application/json; charset=utf-8" `
    -Body $Payload
}

function Serve-Static {
  param(
    [System.Net.Sockets.NetworkStream]$Stream,
    [string]$Method,
    [string]$Path
  )

  if ($Method -notin @("GET", "HEAD")) {
    Write-Json $Stream 405 @{ error = "Metodo no permitido." }
    return
  }

  $CleanPath = [Uri]::UnescapeDataString(($Path -split "\?")[0])
  if ($CleanPath -eq "/") {
    $CleanPath = "/index.html"
  }

  $RelativePath = $CleanPath.TrimStart("/")
  $FilePath = [System.IO.Path]::GetFullPath((Join-Path $Root $RelativePath))
  $RootPath = [System.IO.Path]::GetFullPath($Root)

  if (-not $FilePath.StartsWith($RootPath, [System.StringComparison]::OrdinalIgnoreCase)) {
    Write-Json $Stream 403 @{ error = "Ruta no permitida." }
    return
  }

  if (-not (Test-Path $FilePath -PathType Leaf)) {
    Write-Json $Stream 404 @{ error = "Archivo no encontrado." }
    return
  }

  $Extension = [System.IO.Path]::GetExtension($FilePath).ToLowerInvariant()
  $ContentType = $MimeTypes[$Extension]
  if (-not $ContentType) {
    $ContentType = "application/octet-stream"
  }

  $Bytes = if ($Method -eq "HEAD") { [byte[]]@() } else { [System.IO.File]::ReadAllBytes($FilePath) }
  Write-Response $Stream 200 "OK" $ContentType $Bytes
}

function Handle-Client {
  param([System.Net.Sockets.TcpClient]$Client)

  $Client.ReceiveTimeout = 1000
  $Client.SendTimeout = 10000

  $Stream = $Client.GetStream()
  $HeaderBytes = [System.Collections.Generic.List[byte]]::new()
  $Buffer = New-Object byte[] 1
  $HeaderEnd = [byte[]](13, 10, 13, 10)

  while ($true) {
    $Count = $Stream.Read($Buffer, 0, 1)
    if ($Count -le 0) {
      break
    }

    $HeaderBytes.Add($Buffer[0])
    $HeaderCount = $HeaderBytes.Count

    if (
      $HeaderCount -ge 4 -and
      $HeaderBytes[$HeaderCount - 4] -eq $HeaderEnd[0] -and
      $HeaderBytes[$HeaderCount - 3] -eq $HeaderEnd[1] -and
      $HeaderBytes[$HeaderCount - 2] -eq $HeaderEnd[2] -and
      $HeaderBytes[$HeaderCount - 1] -eq $HeaderEnd[3]
    ) {
      break
    }

    if ($HeaderCount -gt 32000) {
      Write-Json $Stream 400 @{ error = "Headers demasiado grandes." }
      return
    }
  }

  $HeaderText = [System.Text.Encoding]::ASCII.GetString($HeaderBytes.ToArray())
  $HeaderLines = $HeaderText -split "`r`n"
  $RequestLine = $HeaderLines[0]
  if (-not $RequestLine) {
    return
  }

  $RequestParts = $RequestLine.Split(" ")
  if ($RequestParts.Count -lt 2) {
    Write-Json $Stream 400 @{ error = "Request invalido." }
    return
  }

  $Method = $RequestParts[0].ToUpperInvariant()
  $Path = $RequestParts[1]
  $Headers = @{}

  $HeaderLines | Select-Object -Skip 1 | ForEach-Object {
    $Line = $_
    if (-not $Line) {
      return
    }
    $Colon = $Line.IndexOf(":")
    if ($Colon -gt 0) {
      $Headers[$Line.Substring(0, $Colon).ToLowerInvariant()] = $Line.Substring($Colon + 1).Trim()
    }
  }

  $BodyText = ""
  $ContentLength = 0
  if ($Headers["content-length"]) {
    [int]::TryParse($Headers["content-length"], [ref]$ContentLength) | Out-Null
  }

  if ($ContentLength -gt 0) {
    $BodyBytes = New-Object byte[] $ContentLength
    $Read = 0
    while ($Read -lt $ContentLength) {
      $Count = $Stream.Read($BodyBytes, $Read, $ContentLength - $Read)
      if ($Count -le 0) {
        break
      }
      $Read += $Count
    }
    if ($Read -gt 0) {
      $BodyText = [System.Text.Encoding]::UTF8.GetString($BodyBytes, 0, $Read)
    }
  }

  if ($Method -eq "POST" -and ($Path -split "\?")[0] -eq "/api/chat") {
    Handle-Chat $Stream $BodyText
  } else {
    Serve-Static $Stream $Method $Path
  }
}

$Listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
$Listener.Start()

Write-Host "Site running at http://localhost:$Port/"

try {
  while ($true) {
    $Client = $Listener.AcceptTcpClient()
    try {
      Handle-Client $Client
    } catch {
      try {
        Write-Json $Client.GetStream() 500 @{ error = "Error interno del servidor." }
      } catch {}
    } finally {
      $Client.Close()
    }
  }
} finally {
  $Listener.Stop()
}
