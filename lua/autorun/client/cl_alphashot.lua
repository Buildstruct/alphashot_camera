-- alphashot, or jpeg_transparentworld
-- A screenshot with the map see-through, for making transparent icons.
-- Every model in view is kept, so frame the item against the map only.
-- Props, static props and the sky behind it come out solid.
-- Saves a png to data/alphashot/

-- How it works:
-- The view is drawn twice, the map overridden to black, then to white.
-- Where the map shows, the pixel changes, where the item covers it, it doesn't.
-- How much it changed is how see-through it is, so edges come out exact, with no outline of the background.

-- alphashot_temu is the same, but paints the transparency on as a fake checkerboard, see FROM TEMU

-- alphashot_raw skips COMPRESSING, for exactly the pixels worked out, in a much bigger file

-- it all starts at the bottom of the file
-- the pictures are taken in TAKING THE TWO PICTURES, turned into transparency in COMBINING THE TWO PICTURES,
-- saved by WRITING A PNG, shrunk by COMPRESSING, and shown off in PREVIEW


-- ---------------------------------------------------------------------------
-- WRITING A PNG
-- gmod can't encode one from raw pixels, so this writes an uncompressed one, COMPRESSING shrinks it after
-- ---------------------------------------------------------------------------

-- png stores its numbers as 4 bytes, biggest first
local function fourBytes( number )
    local firstByte = bit.band( bit.rshift( number, 24 ), 255 )
    local secondByte = bit.band( bit.rshift( number, 16 ), 255 )
    local thirdByte = bit.band( bit.rshift( number, 8 ), 255 )
    local fourthByte = bit.band( number, 255 )

    return string.char( firstByte, secondByte, thirdByte, fourthByte )

end

-- every png chunk ends in a crc32 of itself, the standard one, built from this table
local crcLookup = {}
for tableIndex = 0, 255 do
    local value = tableIndex
    for _ = 1, 8 do
        local lowestBitSet = bit.band( value, 1 ) == 1
        if lowestBitSet then
            value = bit.bxor( 0xEDB88320, bit.rshift( value, 1 ) )

        else
            value = bit.rshift( value, 1 )

        end
    end
    crcLookup[tableIndex] = value

end

local function crc32( data )
    local crc = 0xFFFFFFFF
    for position = 1, #data do
        local lookupIndex = bit.band( bit.bxor( crc, string.byte( data, position ) ), 255 )
        crc = bit.bxor( crcLookup[lookupIndex], bit.rshift( crc, 8 ) )

    end
    return bit.bnot( crc )

end

-- zlib's own checksum, it goes on the end of the compressed data
local function adler32( data )
    local sumOfBytes = 1
    local sumOfSums = 0
    local dataLength = #data

    -- take the modulo every 4096 bytes instead of every byte
    -- often enough that sumOfSums never outgrows a double's exact range
    for chunkStart = 1, dataLength, 4096 do
        local chunkEnd = math.min( chunkStart + 4095, dataLength )
        for position = chunkStart, chunkEnd do
            sumOfBytes = sumOfBytes + string.byte( data, position )
            sumOfSums = sumOfSums + sumOfBytes

        end
        sumOfBytes = sumOfBytes % 65521
        sumOfSums = sumOfSums % 65521

    end

    return sumOfSums * 65536 + sumOfBytes

end

-- png wants its pixels zlib compressed
-- deflate has an "uncompressed" block type, so we wrap the data in those instead of compressing it
local function wrapInZlibWithoutCompressing( data )
    local zlibHeader = "\120\1"
    local pieces = { zlibHeader }

    local dataLength = #data
    local blockStart = 1
    repeat
        -- an uncompressed block holds at most 65535 bytes
        local blockLength = math.min( 65535, dataLength - blockStart + 1 )
        local isLastBlock = blockStart + blockLength > dataLength

        -- block header: is it the last block, then its length, then its length with every bit flipped
        local flippedLength = bit.bnot( blockLength )
        pieces[#pieces + 1] = string.char(
            isLastBlock and 1 or 0,
            bit.band( blockLength, 255 ),
            bit.rshift( blockLength, 8 ),
            bit.band( flippedLength, 255 ),
            bit.band( bit.rshift( flippedLength, 8 ), 255 )
        )
        pieces[#pieces + 1] = string.sub( data, blockStart, blockStart + blockLength - 1 )

        blockStart = blockStart + blockLength

    until blockStart > dataLength

    pieces[#pieces + 1] = fourBytes( adler32( data ) )

    return table.concat( pieces )

end

-- a png is a list of chunks: length, 4 letter name, data, crc
local function pngChunk( chunkName, chunkData )
    local crc = crc32( chunkName .. chunkData )

    return fourBytes( #chunkData ) .. chunkName .. chunkData .. fourBytes( crc )

end

local function encodePng( width, height, pixelRows )
    local pngSignature = "\137PNG\r\n\26\n"

    local bitDepth = 8
    local colorTypeRgba = 6
    local imageHeader = fourBytes( width ) .. fourBytes( height ) .. string.char( bitDepth, colorTypeRgba, 0, 0, 0 )

    return pngSignature
        .. pngChunk( "IHDR", imageHeader )
        .. pngChunk( "IDAT", wrapInZlibWithoutCompressing( pixelRows ) )
        .. pngChunk( "IEND", "" )

end


-- ---------------------------------------------------------------------------
-- FROM TEMU
-- the transparency, painted on as that grey and white checkerboard
-- ---------------------------------------------------------------------------

local CHECKER_SQUARE_SIZE = 16 -- pixels
local CHECKER_LIGHT = 255
local CHECKER_DARK = 230

-- Flattens one finished rgba pixel onto the checkerboard, it comes out fully opaque
local function paintOnFakeTransparency( row, outputIndex, columnNumber, rowNumber )
    local squareColumn = math.floor( columnNumber / CHECKER_SQUARE_SIZE )
    local squareRow = math.floor( rowNumber / CHECKER_SQUARE_SIZE )
    local isLightSquare = ( squareColumn + squareRow ) % 2 == 0
    local checkerShade = isLightSquare and CHECKER_LIGHT or CHECKER_DARK

    -- blend the pixel over the checker, as much of the checker shows as the pixel is see-through
    local opacity = row[outputIndex + 3] / 255
    for channel = 0, 2 do
        local pixelColor = row[outputIndex + channel]
        row[outputIndex + channel] = math.Round( pixelColor * opacity + checkerShade * ( 1 - opacity ) )

    end
    row[outputIndex + 3] = 255

end


-- ---------------------------------------------------------------------------
-- COMBINING THE TWO PICTURES
-- how much each pixel changed between the black and white map is how see-through it is
-- ---------------------------------------------------------------------------

local BYTES_PER_INPUT_PIXEL = 3 -- the captures are rgb
local BYTES_PER_OUTPUT_PIXEL = 4 -- the png is rgba

-- How much a pixel brightened from the black picture to the white one.
-- All three channels added up, so 0 to 765.
local function brightnessChange( blackPicture, whitePicture, byteIndex )
    local blackRed, blackGreen, blackBlue = string.byte( blackPicture, byteIndex, byteIndex + 2 )
    local whiteRed, whiteGreen, whiteBlue = string.byte( whitePicture, byteIndex, byteIndex + 2 )

    return ( whiteRed - blackRed ) + ( whiteGreen - blackGreen ) + ( whiteBlue - blackBlue )

end

-- The map doesn't come out at exactly 0 and 255 on every map, HDR tonemapping shifts it.
-- So whichever pixel brightened the most is taken as bare map, fully see-through.
local function findBareMapChange( blackPicture, whitePicture )
    local biggestChange = 0

    for byteIndex = 1, #blackPicture, BYTES_PER_INPUT_PIXEL do
        local change = brightnessChange( blackPicture, whitePicture, byteIndex )
        if change > biggestChange then
            biggestChange = change

        end
    end

    return biggestChange

end

-- Writes one rgba pixel into the row, at outputIndex
-- shot is takeAlphashot's, the two pictures and what's known about them
local function writePixel( row, outputIndex, inputIndex, shot )
    -- bare map brightens fully, the item doesn't brighten at all, edges land in between
    local change = brightnessChange( shot.blackPicture, shot.whitePicture, inputIndex )
    local opacity = math.Clamp( 1 - change / shot.bareMapChange, 0, 1 )

    if opacity == 0 then
        row[outputIndex] = 0
        row[outputIndex + 1] = 0
        row[outputIndex + 2] = 0
        row[outputIndex + 3] = 0
        return

    end

    -- against black, a half see-through pixel shows only half its color
    -- so divide by the opacity to get the item's real color back
    local blackRed, blackGreen, blackBlue = string.byte( shot.blackPicture, inputIndex, inputIndex + 2 )
    row[outputIndex] = math.min( 255, math.Round( blackRed / opacity ) )
    row[outputIndex + 1] = math.min( 255, math.Round( blackGreen / opacity ) )
    row[outputIndex + 2] = math.min( 255, math.Round( blackBlue / opacity ) )
    row[outputIndex + 3] = math.Round( opacity * 255 )

end

-- Builds the png's pixel data, every row starts with a filter byte, then its pixels
local function buildPixelRows( shot )
    local width = shot.width
    local rowStrings = {}
    local row = {} -- reused for every row, every slot is overwritten each time

    for rowNumber = 0, shot.height - 1 do
        local noFilter = 0
        row[1] = noFilter

        for columnNumber = 0, width - 1 do
            local pixelNumber = rowNumber * width + columnNumber
            local inputIndex = pixelNumber * BYTES_PER_INPUT_PIXEL + 1
            local outputIndex = columnNumber * BYTES_PER_OUTPUT_PIXEL + 2 -- + 2 skips the filter byte

            writePixel( row, outputIndex, inputIndex, shot )

            if shot.fromTemu then
                paintOnFakeTransparency( row, outputIndex, columnNumber, rowNumber )

            end
        end

        -- turn the row's numbers into a string
        -- string.char can't take a whole row as arguments at once, so in pieces
        local rowLength = 1 + width * BYTES_PER_OUTPUT_PIXEL
        for pieceStart = 1, rowLength, 4096 do
            local pieceEnd = math.min( pieceStart + 4095, rowLength )
            rowStrings[#rowStrings + 1] = string.char( unpack( row, pieceStart, pieceEnd ) )

        end
    end

    return table.concat( rowStrings )

end


-- ---------------------------------------------------------------------------
-- COMPRESSING
-- the engine can write compressed pngs, but only of what's drawn, so the uncompressed one is drawn and captured
-- ---------------------------------------------------------------------------

-- Render targets can't be resized or freed, so there's one per screen size, made the first time it's needed
local function getCompressTarget( width, height )
    return GetRenderTargetEx( "alphashot_compress_" .. width .. "x" .. height, width, height,
        RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_NONE, 0, 0, IMAGE_FORMAT_RGBA8888 )

end

local MAX_CHANNEL_DIFFERENCE = 8 -- out of 255, how far any channel of the copy can drift and still count
local COLOR_IGNORED_BELOW_ALPHA = 16 -- nearly invisible pixels, their color can be anything

-- Whether two rows of rgba pixels are close enough, see the two numbers above
local function rowsRoughlyMatch( copiedRow, expectedRow )
    for byteIndex = 1, #expectedRow, BYTES_PER_OUTPUT_PIXEL do
        local copiedRed, copiedGreen, copiedBlue, copiedAlpha = string.byte( copiedRow, byteIndex, byteIndex + 3 )
        local expectedRed, expectedGreen, expectedBlue, expectedAlpha = string.byte( expectedRow, byteIndex, byteIndex + 3 )

        if math.abs( copiedAlpha - expectedAlpha ) > MAX_CHANNEL_DIFFERENCE then return false end

        if expectedAlpha >= COLOR_IGNORED_BELOW_ALPHA then
            if math.abs( copiedRed - expectedRed ) > MAX_CHANNEL_DIFFERENCE then return false end
            if math.abs( copiedGreen - expectedGreen ) > MAX_CHANNEL_DIFFERENCE then return false end
            if math.abs( copiedBlue - expectedBlue ) > MAX_CHANNEL_DIFFERENCE then return false end

        end
    end

    return true

end

-- Whether the engine's copy is close enough to the pixels we worked out
-- pixelRows has a filter byte at the start of every row, the copy doesn't
local function copyMatches( copiedRgba, pixelRows, width, height )
    local rowBytes = width * BYTES_PER_OUTPUT_PIXEL

    for rowNumber = 0, height - 1 do
        local copiedStart = rowNumber * rowBytes + 1
        local copiedRow = string.sub( copiedRgba, copiedStart, copiedStart + rowBytes - 1 )

        local expectedStart = rowNumber * ( rowBytes + 1 ) + 2 -- + 2 skips the filter byte
        local expectedRow = string.sub( pixelRows, expectedStart, expectedStart + rowBytes - 1 )

        -- comparing whole rows is fast, only rows that differ get checked pixel by pixel
        if copiedRow ~= expectedRow and not rowsRoughlyMatch( copiedRow, expectedRow ) then return false end

    end

    return true

end

-- Materials are never freed, so a new path every shot leaks a full screen texture every shot.
-- Instead it's one path per screen size, like the render targets, reloaded from disk each time.
-- Loads pngPath as a material, flags as Material takes them, made fresh from the file on disk
local function loadReusedMaterial( pngPath, flags )
    local material = Material( "data/" .. pngPath, flags )
    if material:IsError() then return material end

    -- Material hands back the cached one, still holding the last shot, until it's reloaded
    material:GetTexture( "$basetexture" ):Download()
    return material

end

-- Returns the compressed png, or nil if the engine's copy came out too different
local function compressPng( uncompressedPng, pixelRows, width, height )
    -- the engine only loads pictures from files, so the uncompressed one goes in a temp file
    local tempPath = "alphashot/compressing_" .. width .. "x" .. height .. ".png"
    file.Write( tempPath, uncompressedPng )

    -- no "smooth", so every pixel is copied as is, not blended with its neighbours
    local material = loadReusedMaterial( tempPath )
    if material:IsError() then
        file.Delete( tempPath )
        return nil

    end

    render.PushRenderTarget( getCompressTarget( width, height ) )
    render.Clear( 0, 0, 0, 0 )

    -- the wiki warns depth leaks into the alpha of png captures with this on
    render.SetWriteDepthToDestAlpha( false )

    -- copy the pixels straight in, alpha included, instead of blending them onto the cleared target
    render.OverrideBlend( true, BLEND_ONE, BLEND_ZERO, BLENDFUNC_ADD, BLEND_ONE, BLEND_ZERO, BLENDFUNC_ADD )

    cam.Start2D()
        surface.SetDrawColor( 255, 255, 255, 255 )
        surface.SetMaterial( material )
        surface.DrawTexturedRect( 0, 0, width, height )
    cam.End2D()

    render.OverrideBlend( false )
    render.SetWriteDepthToDestAlpha( true )

    local compressed = render.Capture( { format = "png", x = 0, y = 0, w = width, h = height, alpha = true } )
    local copiedRgba = render.Capture( { format = "rgba", x = 0, y = 0, w = width, h = height } )

    render.PopRenderTarget()
    file.Delete( tempPath ) -- not before, the texture may only load on its first draw

    if not compressed or not copiedRgba then return nil end

    -- a copy that's off by a little would never error, it'd just be quietly wrong
    if not copyMatches( copiedRgba, pixelRows, width, height ) then return nil end

    return compressed

end


-- ---------------------------------------------------------------------------
-- TAKING THE TWO PICTURES
-- the player's view, once with the map painted black, once white
-- ---------------------------------------------------------------------------

-- $nofog, so distant map doesn't fade towards the fog color and read as part of the item
local blackMaterial = CreateMaterial( "alphashot_black", "UnlitGeneric", {
    ["$basetexture"] = "vgui/white",
    ["$color"] = "[0 0 0]",
    ["$nofog"] = 1,
} )
local whiteMaterial = CreateMaterial( "alphashot_white", "UnlitGeneric", {
    ["$basetexture"] = "vgui/white",
    ["$nofog"] = 1,
} )

local function captureWithMapAs( mapMaterial, width, height )
    -- paint the map, brush entities included, in one flat color
    render.WorldMaterialOverride( mapMaterial )
    render.BrushMaterialOverride( mapMaterial )

    -- draw what the player is seeing, minus their hud and gun
    render.RenderView( {
        x = 0,
        y = 0,
        w = width,
        h = height,
        drawhud = false,
        drawviewmodel = true,
        drawmonitors = false,
    } )

    -- put the map back before anything else draws
    render.WorldMaterialOverride()
    render.BrushMaterialOverride()

    return render.Capture( { format = "rgb", x = 0, y = 0, w = width, h = height } )

end


-- ---------------------------------------------------------------------------
-- PREVIEW
-- the shot just taken, in the bottom right for a few seconds, then it slides off
-- ---------------------------------------------------------------------------

local PREVIEW_HOLD_SECONDS = 5
local PREVIEW_SLIDE_SECONDS = 0.5
local PREVIEW_WIDTH = 0.25 -- of the screen's width, the height keeps the shot's shape
local PREVIEW_MARGIN = 16 -- pixels from the screen's edges

local showCameraRoll = CreateClientConVar( "alphashot_showcameraroll", "1", true, false, "Show each alphashot in the bottom right for a few seconds after it's taken.", 0, 1 )

local previewMaterial
local previewFirstDrawnAt -- nil until it's actually on screen, the countdown starts then

local function drawPreview()
    -- the countdown starts on the first frame it's actually seen
    -- not while encoding froze the game, or while the camera was still out
    local now = RealTime()
    previewFirstDrawnAt = previewFirstDrawnAt or now
    local shownFor = now - previewFirstDrawnAt

    -- turning the convar off clears one that's already showing
    local finished = shownFor > PREVIEW_HOLD_SECONDS + PREVIEW_SLIDE_SECONDS
    if finished or not showCameraRoll:GetBool() then
        previewMaterial = nil
        hook.Remove( "HUDPaint", "alphashot_preview" )
        return

    end

    local width = ScrW() * PREVIEW_WIDTH
    local height = width * previewMaterial:Height() / previewMaterial:Width()
    local x = ScrW() - PREVIEW_MARGIN - width
    local y = ScrH() - PREVIEW_MARGIN - height

    -- once the hold is up, slide off the right edge, starting slow and speeding up
    local slideProgress = math.Clamp( ( shownFor - PREVIEW_HOLD_SECONDS ) / PREVIEW_SLIDE_SECONDS, 0, 1 )
    local easedProgress = slideProgress * slideProgress
    x = x + easedProgress * ( width + PREVIEW_MARGIN )

    surface.SetDrawColor( 255, 255, 255, 255 )
    surface.SetMaterial( previewMaterial )
    surface.DrawTexturedRect( x, y, width, height )

end

-- Returns false if the png wouldn't load
-- it's loaded from its own copy, not the saved file, see loadReusedMaterial
-- the copy stays on disk, the preview draws from it for seconds after
local function showPreview( png, width, height )
    local previewPath = "alphashot/preview_" .. width .. "x" .. height .. ".png"
    file.Write( previewPath, png )

    local material = loadReusedMaterial( previewPath, "smooth" )
    if material:IsError() then return false end

    -- a new shot replaces whatever's showing, and gets its own full countdown
    previewMaterial = material
    previewFirstDrawnAt = nil

    -- the camera hides the HUD, HUDPaint included, so this waits until it's put away
    hook.Add( "HUDPaint", "alphashot_preview", drawPreview )
    return true

end


-- ---------------------------------------------------------------------------
-- THE COMMAND
-- what runs it all, the console commands, and saving the shot
-- ---------------------------------------------------------------------------

local savedColor = Color( 0, 255, 255 )
local failedColor = Color( 255, 120, 80 )

-- Two shots in the same second would share a name, so the second gets _2, the next _3, and so on.
local function freeFileName( baseName )
    local fileName = baseName .. ".png"
    local count = 1
    while file.Exists( "alphashot/" .. fileName, "DATA" ) do
        count = count + 1
        fileName = baseName .. "_" .. count .. ".png"

    end
    return fileName

end

-- The pictures are drawn on the real screen, and saving freezes the game for a few seconds after.
-- Without putting the screen back, the white picture sits there the whole freeze.
-- Our own target, not the screen effect texture, the renders can run other addons' hooks that draw into that.
local function getScreenCopyTarget( width, height )
    return GetRenderTarget( "alphashot_screencopy_" .. width .. "x" .. height, width, height )

end

-- options.fromTemu paints on the fake checkerboard
-- options.uncompressed skips COMPRESSING, saving exactly the pixels worked out here
local function takeAlphashot( options )
    local width, height = ScrW(), ScrH()

    local screenCopy = getScreenCopyTarget( width, height )
    render.CopyRenderTargetToTexture( screenCopy )

    local blackPicture = captureWithMapAs( blackMaterial, width, height )
    local whitePicture = captureWithMapAs( whiteMaterial, width, height )

    -- before anything slow, so the freeze shows the frame from before the shot
    render.DrawTextureToScreen( screenCopy )

    if not blackPicture or not whitePicture then
        chat.AddText( failedColor, "Alphashot failed, the capture came back empty." )
        return

    end

    local bareMapChange = findBareMapChange( blackPicture, whitePicture )
    if bareMapChange <= 0 then
        chat.AddText( failedColor, "Alphashot failed, the map didn't change between pictures, nothing to make see-through." )
        return

    end

    local shot = {
        blackPicture = blackPicture,
        whitePicture = whitePicture,
        width = width,
        height = height,
        bareMapChange = bareMapChange,
        fromTemu = options.fromTemu,
    }
    local pixelRows = buildPixelRows( shot )
    local png = encodePng( width, height, pixelRows )

    file.CreateDir( "alphashot" )
    local savedRaw = options.uncompressed
    if not savedRaw then
        local compressed = compressPng( png, pixelRows, width, height )
        if compressed then
            png = compressed

        else
            savedRaw = true
            chat.AddText( failedColor, "AlphaShot™ compression failed. Saved raw." )

        end
    end

    local suffix = ""
    if options.fromTemu then suffix = suffix .. "_temu" end
    if savedRaw then suffix = suffix .. "_RAW" end
    local path = "alphashot/" .. freeFileName( os.date( "%Y%m%d_%H%M%S" ) .. suffix )

    file.Write( path, png )
    local fileSize = " (" .. string.NiceSize( #png ) .. ")"
    if options.fromTemu then
        chat.AddText( savedColor, "Saved alphashot with TRUE REAL CLEAR transparency (genuine!!) to garrysmod/data/" .. path .. fileSize )

    else
        chat.AddText( savedColor, "Saved alphashot to garrysmod/data/" .. path .. fileSize )

    end

    if showCameraRoll:GetBool() and not showPreview( png, width, height ) then
        chat.AddText( failedColor, "Couldn't load it back for the preview, the png may be broken." )

    end
end

local function requestAlphashot( options )
    gui.HideGameUI() -- captures come back empty while it's open

    -- captures only work while rendering, so it's taken next frame
    hook.Add( "PostRender", "alphashot", function()
        hook.Remove( "PostRender", "alphashot" )
        takeAlphashot( options )

    end )
end

local function requestNormalAlphashot()
    requestAlphashot( {} )

end

local function requestRawAlphashot()
    requestAlphashot( { uncompressed = true } )

end

local function requestTemuAlphashot()
    requestAlphashot( { fromTemu = true } )

end

local helpText = "From the AlphaShot™ Camera addon. A screenshot with the map see-through, for transparent icons. Saves to data/alphashot/"
concommand.Add( "alphashot", requestNormalAlphashot, nil, helpText )
concommand.Add( "jpeg_transparentworld", requestNormalAlphashot, nil, helpText )

local rawHelpText = "From the AlphaShot™ Camera addon. An alphashot left uncompressed, big, but exactly what was worked out. Saves to data/alphashot/"
concommand.Add( "alphashot_raw", requestRawAlphashot, nil, rawHelpText )

local temuHelpText = "From the AlphaShot™ Camera addon. Screenshot with TRUE REAL CLEAR transparency (100% genuine, ships free). Saves to data/alphashot/"
concommand.Add( "alphashot_temu", requestTemuAlphashot, nil, temuHelpText )
