-- The sandbox camera, but it takes alphashots instead of jpegs.
-- Everything else, zoom, roll, the shutter, is gmod_camera's.

AddCSLuaFile()

SWEP.Base = "gmod_camera"

SWEP.PrintName = "AlphaShot™ Camera"
SWEP.Author = "StrawWagen"
SWEP.Purpose = "Takes pictures with real transparency"
SWEP.Instructions = "Make sure to keep the SKY out of the background\nPRIMARY to take a picture, saved to data/alphashot/"
SWEP.Spawnable = true

SWEP.ShotCommand = "alphashot" -- what clicking runs, alphashot_camera_temu swaps it

-- gmod_camera's, with ShotCommand in place of jpeg
function SWEP:PrimaryAttack()
    self:DoShootEffect()

    -- the picture is taken clientside, so in multiplayer the server has nothing to do
    if not game.SinglePlayer() and SERVER then return end
    if CLIENT and not IsFirstTimePredicted() then return end

    local owner = self:GetOwner()
    if not owner:IsPlayer() then return end

    if CLIENT then
        RunConsoleCommand( self.ShotCommand )

    else
        -- singleplayer doesn't run PrimaryAttack clientside
        owner:SendLua( "RunConsoleCommand( \"" .. self.ShotCommand .. "\" )" )

    end
end

if not SERVER then return end
if not GAMEMODE.RandomlySpawnEntTbl then return end

-- lying around the map in Hunter's Glee, rarer than the temu one
GAMEMODE:RandomlySpawnEntTbl( "alphashot_camera", {
    maxCount = 1,
    chance = math.Rand( 0.5, 5 ),
    radius = math.random( 1000, 10000 ),
} )
