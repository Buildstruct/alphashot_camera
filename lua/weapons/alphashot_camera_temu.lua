-- The AlphaShot™ Camera, from temu.
-- The transparency comes painted on, as a grey and white checkerboard.

AddCSLuaFile()

SWEP.Base = "alphashot_camera"

SWEP.PrintName = "AlphaShot™ Camera (from temu)"
SWEP.Purpose = "Takes pictures with TRUE REAL CLEAR transparency.(100% genuine transparent images)"
SWEP.Spawnable = true

SWEP.ShotCommand = "alphashot_temu"

if not SERVER then return end
if not GAMEMODE.RandomlySpawnEntTbl then return end

-- lying around the map in Hunter's Glee, more often than the real one, it's cheaper
GAMEMODE:RandomlySpawnEntTbl( "alphashot_camera_temu", {
    maxCount = 1,
    chance = math.Rand( 1, 15 ),
    radius = math.random( 1000, 10000 ),
} )
