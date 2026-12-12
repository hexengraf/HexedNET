class MutHexedNET extends Mutator
    config(HexedNET);

struct HxNTClassOverride
{
    var class<Weapon> TargetClass;
    var class<Weapon> NETClass;
};

const WARMUP_COUNT = 10;
const DELTA_TIME_ALPHA = 0.008;

var config float PingFrequency;
var config int LagCompensationLimit;
var config int ProjectileCompensationLimit;
var config int MaxCollisionCheckRate;
var config int LocationErrorTolerance;
var config float AngleErrorTolerance;
var config bool bForceStartFireRPCs;
var config bool bClientSideCollisions;
var config int PingSpikeTolerance;
var config bool bRubberbandingFix;
var config bool bLinkMeshes;
var array<string> DisabledWeapons;
var config string DisabledWeaponsList;

var const array<HxNTClassOverride> ClassOverrides;
var private array<HxNTPawnTracker> PawnTrackers;
var private HxNTPawnTracker PCC;
var private array<HxNTProjectileTracker> ProjectileTrackers;
var private float AvgDT;
var private float FwdTimeStep;
var private int TickCount;

static function FillPlayInfo(PlayInfo PI)
{
    Super.FillPlayInfo(PI);
    PI.AddSetting("HexedNET", "PingFrequency", "Ping frequency", 0, 1, "Text", "8;0.5:20.0");
    PI.AddSetting("HexedNET", "LagCompensationLimit", "Lag compensation limit", 0, 2, "Text", "3;50:500");
    PI.AddSetting("HexedNET", "ProjectileCompensationLimit", "Projectile compensation limit", 0, 3, "Text", "3;50:500");
    PI.AddSetting("HexedNET", "MaxCollisionCheckRate", "Maximum collision check rate", 0, 4, "Text", "3;25:200");
    PI.AddSetting("HexedNET", "LocationErrorTolerance", "Location error tolerance", 0, 5, "Text", "3;10:100");
    PI.AddSetting("HexedNET", "AngleErrorTolerance", "Angle error tolerance", 0, 6, "Text", "8;-1.0:1.0");
    PI.AddSetting("HexedNET", "bForceStartFireRPCs", "Force start fire RPCs", 0, 7, "Check");
    PI.AddSetting("HexedNET", "bClientSideCollisions", "Client-side collisions", 0, 8, "Check");
    PI.AddSetting("HexedNET", "PingSpikeTolerance", "Ping spike tolerance", 0, 9, "Text", "3;5:500");
    PI.AddSetting("HexedNET", "bRubberbandingFix", "Rubberbanding fix", 0, 10, "Check");
    PI.AddSetting("HexedNET", "bLinkMeshes", "Link meshes", 0, 11, "Check");
    PI.AddSetting("HexedNET", "DisabledWeaponsList", "Disabled weapons", 0, 12, "Text", "512");
}

static event string GetDescriptionText(string PropName)
{
    switch (PropName)
    {
        case "PingFrequency": return "Ping updates per second.";
        case "LagCompensationLimit": return "Maximum hitscan compensation in milliseconds.";
        case "ProjectileCompensationLimit": return "Maximum projectile compensation in milliseconds.";
        case "MaxCollisionCheckRate": return "Maximum collision checks per second.";
        case "LocationErrorTolerance": return "Maximum firing location error in Unreal units.";
        case "AngleErrorTolerance": return "Minimum firing direction dot product.";
        case "bForceStartFireRPCs": return "Force remote start-fire calls.";
        case "bClientSideCollisions": return "Enable client-side collision prediction.";
        case "PingSpikeTolerance": return "Ping spike tolerance in milliseconds.";
        case "bRubberbandingFix": return "Use the rubberbanding fix with the stock player controller.";
        case "bLinkMeshes": return "Link collision meshes.";
        case "DisabledWeaponsList": return "Comma-separated stock weapon class names; restart the server to apply.";
    }
    return Super.GetDescriptionText(PropName);
}

event PostBeginPlay()
{
    local int i;

    Super.PostBeginPlay();
    if (!bDeleteMe && !bPendingDelete)
    {
        DisabledWeapons.Length = 0;
        Split(DisabledWeaponsList, ",", DisabledWeapons);
        for (i = DisabledWeapons.Length - 1; i >= 0; --i)
        {
            while (Left(DisabledWeapons[i], 1) == " ")
                DisabledWeapons[i] = Mid(DisabledWeapons[i], 1);
            while (Right(DisabledWeapons[i], 1) == " ")
                DisabledWeapons[i] = Left(DisabledWeapons[i], Len(DisabledWeapons[i]) - 1);
            if (DisabledWeapons[i] == "")
                DisabledWeapons.Remove(i, 1);
        }
        ValidateDisabledWeapons();
        ApplyClassOverridesToMutators();
        if (bRubberbandingFix)
        {
            if (Level.Game.PlayerControllerClassName ~= string(class'xPlayer'))
                Level.Game.PlayerControllerClassName = string(class'HxNTPlayer');
            else
                Log("HexedNET: rubberbanding fix skipped for custom player controller "
                    $ Level.Game.PlayerControllerClassName);
        }
    }
}

function ValidateDisabledWeapons()
{
    local int i, j;
    local bool bFound;

    for (i = 0; i < DisabledWeapons.Length; ++i)
    {
        bFound = false;
        for (j = 0; j < ClassOverrides.Length; ++j)
            if (DisabledWeapons[i] ~= string(ClassOverrides[j].TargetClass))
            {
                bFound = true;
                break;
            }
        if (!bFound)
            Warn("HexedNET: unknown disabled weapon " $ DisabledWeapons[i]);
    }
}

function HxNTClient GetClientReplicationInfo(PlayerController PC)
{
    local HxNTClient Client;

    if (PC == None)
        return None;
    foreach DynamicActors(class'HxNTClient', Client)
        if (Client.Owner == PC)
            return Client;
    return None;
}

function bool IsWeaponEnabled(class<Weapon> WeaponClass)
{
    local int i;

    for (i = 0; i < DisabledWeapons.Length; ++i)
        if (DisabledWeapons[i] ~= string(WeaponClass))
            return false;
    return true;
}

function NotifyLogout(Controller Exiting)
{
    local HxNTClient Client;

    Client = GetClientReplicationInfo(PlayerController(Exiting));
    if (Client != None)
        Client.Destroy();
    Super.NotifyLogout(Exiting);
}

function Tick(float DeltaTime)
{
    Super.Tick(DeltaTime);
    if (TickCount < WARMUP_COUNT)
    {
        ++TickCount;
        AvgDT = AvgDT + (DeltaTime - AvgDT) / TickCount;
    }
    else
    {
        AvgDT = AvgDT + (DeltaTime - AvgDT) * DELTA_TIME_ALPHA;
    }
    FwdTimeStep = FMax(1.0 / MaxCollisionCheckRate * Level.TimeDilation, AvgDT);
}

function bool MutatorIsAllowed()
{
    return Super.MutatorIsAllowed() && Level.NetMode != NM_Standalone;
}

function AddMutator(Mutator M)
{
    Super.AddMutator(M);
    if (M.DefaultWeaponName != "")
    {
        ApplyClassOverridesToMutator(M);
    }
}

function DriverEnteredVehicle(Vehicle V, Pawn P)
{
    local HxNTPawnTracker Tracker;

    Tracker = FindPawnTracker(P);
    if (Tracker != None)
    {
        Tracker.SetTracked(V);
    }
    Super.DriverEnteredVehicle(V, P);
}

function DriverLeftVehicle(Vehicle V, Pawn P)
{
    local HxNTPawnTracker Tracker;

    Tracker = FindPawnTracker(V);
    if (Tracker != None)
    {
        Tracker.SetTracked(P);
    }
    Super.DriverLeftVehicle(V, P);
}

function bool CheckReplacement(Actor Other, out byte bSuperRelevant)
{
    local HxNTClient Client;

    if (PlayerController(Other) != None && !Other.IsA('MessagingSpectator'))
    {
        Client = GetClientReplicationInfo(PlayerController(Other));
        if (Client == None)
        {
            Client = Spawn(class'HxNTClient', Other);
            if (Client != None)
                Client.SetupServer(Self, PlayerController(Other));
            else
                Warn("HexedNET could not create client replication info for " $ Other);
        }
    }
    else if (xPawn(Other) != None)
    {
        SpawnPawnTracker(xPawn(Other));
    }
    else if (xWeaponBase(Other) != None)
    {
        ApplyClassOverridesToWeaponBase(xWeaponBase(Other));
    }
    else if (WeaponPickup(Other) != None)
    {
        ApplyClassOverridesToWeaponPickup(WeaponPickup(Other));
    }
    else if (WeaponLocker(Other) != None)
    {
        ApplyClassOverridesToWeaponLocker(WeaponLocker(Other));
    }
    return Super.CheckReplacement(Other, bSuperRelevant);
}

function string GetInventoryClassOverride(string InventoryClassName)
{
    local int i;

    InventoryClassName = Super.GetInventoryClassOverride(InventoryClassName);
    for (i = 0; i < ClassOverrides.Length; ++i)
    {
        if (InventoryClassName ~= string(ClassOverrides[i].TargetClass))
        {
            if (ClassOverrides[i].NETClass != None && IsWeaponEnabled(ClassOverrides[i].TargetClass))
            {
                return string(ClassOverrides[i].NETClass);
            }
            break;
        }
    }
    return InventoryClassName;
}

function Rewind(float CompensationTime)
{
    local int i;

    for (i = PawnTrackers.Length - 1; i >= 0; --i)
    {
        if (PawnTrackers[i].Tracked == None)
        {
            PawnTrackers[i].Destroy();
            PawnTrackers.Remove(i, 1);
        }
        else
        {
            PawnTrackers[i].Rewind(CompensationTime);
        }
    }
    for (i = ProjectileTrackers.Length - 1; i >= 0; --i)
    {
        if (ProjectileTrackers[i] == None)
        {
            ProjectileTrackers.Remove(i, 1);
        }
        else
        {
            ProjectileTrackers[i].Rewind(CompensationTime);
        }
    }
}

function UndoRewind()
{
    local int i;

    for (i = PawnTrackers.Length - 1; i >= 0; --i)
    {
        if (PawnTrackers[i].Tracked == None)
        {
            PawnTrackers[i].Destroy();
            PawnTrackers.Remove(i, 1);
        }
        else
        {
            PawnTrackers[i].UndoRewind();
        }
    }
    for (i = ProjectileTrackers.Length - 1; i >= 0; --i)
    {
        if (ProjectileTrackers[i] == None)
        {
            ProjectileTrackers.Remove(i, 1);
        }
        else
        {
            ProjectileTrackers[i].UndoRewind();
        }
    }
}

function SpawnPawnTracker(Pawn P)
{
    local int i;

    i = PawnTrackers.Length;
    PawnTrackers[i] = Spawn(class'HxNTPawnTracker', Self);
    PawnTrackers[i].SetTracked(P);
    PrunePawnTrackers();
}

function HxNTPawnTracker FindPawnTracker(Pawn P)
{
    local int i;

    for (i = 0; i < PawnTrackers.Length; ++i)
    {
        if (P == PawnTrackers[i].Tracked)
        {
            return PawnTrackers[i];
        }
    }
    return None;
}

function PrunePawnTrackers()
{
    local int i;

    for (i = PawnTrackers.Length - 1; i >= 0; --i)
    {
        if (PawnTrackers[i].Tracked == None)
        {
            PawnTrackers[i].Destroy();
            PawnTrackers.Remove(i, 1);
        }
    }
}

function RegisterShockProjectile(HxNet_ShockProjectile P)
{
    local HxNTProjectileTracker Tracker;

    if (P != None)
    {
        Tracker = Spawn(class'HxNTProjectileTracker', Self);
        P.SetTracker(Tracker);
        ProjectileTrackers[ProjectileTrackers.Length] = Tracker;
    }
}

function RemoveProjectileTracker(HxNTProjectileTracker Tracker)
{
    local int i;

    for (i = 0; i < ProjectileTrackers.Length; ++i)
    {
        if (ProjectileTrackers[i] == Tracker)
        {
            ProjectileTrackers.Remove(i, 1);
            break;
        }
    }
}

function Actor RewoundTrace(Weapon Weapon,
                            out Vector HitLocation,
                            out Vector HitNormal,
                            Vector End,
                            Vector Start,
                            optional Vector Extent,
                            optional bool bHitInstigator,
                            optional Vector PastLocation)
{
    local Actor Hit;
    local Actor Tracked;

    foreach TraceActors(class'Actor', Hit, HitLocation, HitNormal, End, Start, Extent)
    {
        if (Hit.IsA('HxNTPawnTracker'))
        {
            PastLocation = HitLocation;
            Tracked = HxNTPawnTracker(Hit).GetTracked(HitLocation);
            if (Tracked != None && (bHitInstigator || Tracked != Weapon.Instigator))
            {
                Hit = Tracked;
                break;
            }
        }
        else if (Hit.IsA('HxNTProjectileTracker'))
        {
            PastLocation = HitLocation;
            Hit = HxNTProjectileTracker(Hit).GetTracked(HitLocation);
            break;
        }
        else if ((Hit.bBlockActors || Hit.bProjTarget || Hit.bWorldGeometry) && !IsTracked(Hit))
        {
            PastLocation = HitLocation;
            break;
        }
    }
    return Hit;
}

function Actor ReconTrace(Weapon Weapon,
                          out Vector HitLocation,
                          out Vector HitNormal,
                          Vector End,
                          Vector Start,
                          float CompensationTime,
                          Actor Expected,
                          optional Vector PastLocation)
{
    local Actor Hit;
    local Actor Other;
    local Vector SavedHitLocation;
    local Vector SavedHitNormal;
    local float OlderTime;
    local float NewerTime;
    local float NewerLimit;
    local float OlderLimit;
    local float TimeStep;
    local int StepCount;
    local int i;

    Rewind(CompensationTime);
    Hit = RewoundTrace(Weapon, HitLocation, HitNormal, End, Start,,, PastLocation);
    if (Hit != Expected
        && ((Expected != None && IsTracked(Expected)) || (Hit != None && IsTracked(Hit))))
    {
        SavedHitLocation = HitLocation;
        SavedHitNormal = HitNormal;
        OlderLimit = GetPingSpikeTolerance();
        TimeStep = FMin(AvgDT, OlderLimit * 0.5);
        StepCount = int(OlderLimit / TimeStep) + 2;
        NewerLimit = FMax(CompensationTime - OlderLimit, 0.0);
        OlderLimit = FMin(CompensationTime + OlderLimit, GetCompensationLimit());
        OlderTime = CompensationTime;
        NewerTime = CompensationTime;
        for (i = 1; i < StepCount; ++i)
        {
            if (NewerTime > NewerLimit)
            {
                NewerTime = FMax(CompensationTime - i * TimeStep, NewerLimit);
                Rewind(NewerTime);
                Other = RewoundTrace(Weapon, HitLocation, HitNormal, End, Start,,, PastLocation);
                if (Other == Expected)
                {
                    return Other;
                }
            }
            if (OlderTime < OlderLimit)
            {
                OlderTime = FMin(CompensationTime + i * TimeStep, OlderLimit);
                Rewind(OlderTime);
                Other = RewoundTrace(Weapon, HitLocation, HitNormal, End, Start,,, PastLocation);
                if (Other == Expected)
                {
                    return Other;
                }
            }
        }
        HitLocation = SavedHitLocation;
        HitNormal = SavedHitNormal;
        Rewind(CompensationTime);
    }
    return Hit;
}

// TODO: handle bSwitchToZeroCollision
function ForwardLinearProjectile(Weapon W, Projectile P, float CompensationTime)
{
    local Vector Extent;
    local Vector Start;
    local Vector HitLocation;
    local Vector HitNormal;
    local Actor Hit;
    local float RemainingTime;
    local float TimeStep;
    local float Counter;

    DisableCollision(P);
    Extent = P.GetCollisionExtent();
    RemainingTime = CompensationTime;
    while (RemainingTime > 0.0)
    {
        TimeStep = FMin(FwdTimeStep, RemainingTime);
        RemainingTime -= TimeStep;
        Counter += TimeStep;
        Start = P.Location;
        P.AutonomousPhysics(TimeStep);
        Rewind(RemainingTime);
        Hit = RewoundTrace(W, HitLocation, HitNormal, P.Location, Start, Extent);
        if (Hit != None)
        {
            P.SetLocation(HitLocation);
            break;
        }
        if (ForwardProjectileTimer(P, TimeStep, Counter))
        {
            Extent = P.GetCollisionExtent();
        }
    }
    UndoRewind();
    if (P != None)
    {
        ForwardProjectileLifeSpan(P, CompensationTime, Counter);
        RestoreCollision(P);
    }
}

function ForwardLinearProjectiles(Weapon W, array<Projectile> Projectiles, float CompensationTime)
{
    local Vector Extent;
    local Vector Start;
    local Vector HitLocation;
    local Vector HitNormal;
    local Actor Hit;
    local float RemainingTime;
    local float TimeStep;
    local array<float> Counters;
    local array<byte> Done;
    local int i;

    Done.Length = Projectiles.Length;
    Counters.Length = Projectiles.Length;
    for (i = 0; i < Projectiles.Length; ++i)
    {
        if (Projectiles[i] != None)
        {
            DisableCollision(Projectiles[i]);
        }
    }
    RemainingTime = CompensationTime;
    while (RemainingTime > 0.0)
    {
        TimeStep = FMin(FwdTimeStep, RemainingTime);
        RemainingTime -= TimeStep;
        for (i = 0; i < Projectiles.Length; ++i)
        {
            if (Done[i] == 1 || Projectiles[i] == None)
            {
                continue;
            }
            Extent = Projectiles[i].GetCollisionExtent();
            Start = Projectiles[i].Location;
            Projectiles[i].AutonomousPhysics(TimeStep);
            Rewind(RemainingTime);
            Hit = RewoundTrace(W, HitLocation, HitNormal, Projectiles[i].Location, Start, Extent);
            if (Hit != None)
            {
                if (Projectiles[i].IsA('RocketProj'))
                {
                    class'HxNet_RocketProj'.static.RemoveFromFlock(RocketProj(Projectiles[i]));
                }
                Projectiles[i].SetLocation(HitLocation);
                Done[i] = 1;
            }
        }
        for (i = 0; i < Projectiles.Length; ++i)
        {
            if (Done[i] == 0)
            {
                ForwardProjectileTimer(Projectiles[i], TimeStep, Counters[i]);
            }
        }
    }
    UndoRewind();
    for (i = 0; i < Projectiles.Length; ++i)
    {
        if (Projectiles[i] != None)
        {
            ForwardProjectileLifeSpan(Projectiles[i], CompensationTime, Counters[i]);
            RestoreCollision(Projectiles[i]);
        }
    }
}

// TODO: find a clean way to fix sliding on walls if hit is right outside the extrapolation range.
// Stupid native code uses the remaining movement delta to calculate a sliding movement instead of
// checking the Velocity vector (which would be zeroed out by HitWall).
function ForwardFallingProjectile(Weapon W,
                                  Projectile P,
                                  float CompensationTime,
                                  optional bool bSticky)
{
    local Vector Extent;
    local Vector Start;
    local Actor Hit;
    local Vector HitLocation;
    local Vector HitNormal;
    local float RemainingTime;
    local float TimeStep;
    local float Counter;

    DisableCollision(P);
    Extent = P.GetCollisionExtent();
    RemainingTime = CompensationTime;
    while (RemainingTime > 0.0)
    {
        TimeStep = FMin(FwdTimeStep, RemainingTime);
        RemainingTime -= TimeStep;
        Start = P.Location;
        P.AutonomousPhysics(TimeStep);
        Rewind(RemainingTime);
        Hit = RewoundTrace(W, HitLocation, HitNormal, P.Location, Start, Extent);
        if (Hit != None && P.bSwitchToZeroCollision
            && SwitchToZeroCollision(W, Hit, Start, HitLocation))
        {
            Extent = Vect(0, 0, 0);
            P.bSwitchToZeroCollision = false;
            P.ZeroCollider = Hit;
            Hit = RewoundTrace(W, HitLocation, HitNormal, P.Location, Start);
        }
        if (Hit != None)
        {
            P.SetLocation(HitLocation);
            break;
        }
        if (ForwardProjectileTimer(P, TimeStep, Counter))
        {
            Extent = P.GetCollisionExtent();
        }
    }
    UndoRewind();
    if (P != None)
    {
        ForwardProjectileLifeSpan(P, CompensationTime, Counter);
        RestoreCollision(P);
        if (P != None && bSticky && Hit != None && !Hit.IsA('Pawn') && !Hit.IsA('Projectile'))
        {
            P.HitWall(HitNormal, Hit);
        }
    }
}

function ForwardBouncingProjectile(Weapon W, Projectile P, float CompensationTime)
{
    local Vector Extent;
    local Vector Start;
    local Vector PreviousVelocity;
    local Actor Hit;
    local Vector HitLocation;
    local Vector HitNormal;
    local float RemainingTime;
    local float TimeStep;
    local float Counter;
    local bool bHitInstigator;

    DisableCollision(P);
    Extent = P.GetCollisionExtent();
    RemainingTime = CompensationTime;
    while (RemainingTime > 0.0)
    {
        TimeStep = FMin(FwdTimeStep, RemainingTime);
        RemainingTime -= TimeStep;
        Start = P.Location;
        PreviousVelocity = P.Velocity;
        P.AutonomousPhysics(TimeStep);
        Rewind(RemainingTime);
        Hit = RewoundTrace(W, HitLocation, HitNormal, P.Location, Start, Extent, bHitInstigator);
        if (Hit != None)
        {
            if (!Hit.IsA('Pawn'))
            {
                UndoRewind();
                P.SetLocation(Start);
                RestoreCollision(P);
                if (P != None)
                {
                    P.Velocity = PreviousVelocity;
                    P.AutonomousPhysics(TimeStep);
                }
                if (P == None || P.bDeleteMe)
                {
                    break;
                }
                DisableCollision(P);
            }
            else
            {
                P.SetLocation(HitLocation);
                break;
            }
            bHitInstigator = true;
        }
        if (ForwardProjectileTimer(P, TimeStep, Counter))
        {
            Extent = P.GetCollisionExtent();
        }
    }
    UndoRewind();
    if (P != None)
    {
        ForwardProjectileLifeSpan(P, CompensationTime, Counter);
        RestoreCollision(P);
    }
}

function ApplyClassOverridesToMutators()
{
    local Mutator M;

    for (M = Level.Game.BaseMutator; M != None; M = M.NextMutator)
    {
        if (M.DefaultWeaponName != "")
        {
            ApplyClassOverridesToMutator(M);
        }
    }
}

function ApplyClassOverridesToMutator(Mutator M)
{
    local int i;

    for (i = 0; i < ClassOverrides.Length; ++i)
    {
        if (M.DefaultWeaponName ~= string(ClassOverrides[i].TargetClass))
        {
            if (ClassOverrides[i].NETClass != None && IsWeaponEnabled(ClassOverrides[i].TargetClass))
            {
                M.DefaultWeaponName = string(ClassOverrides[i].NETClass);
                if (M.DefaultWeapon != None)
                {
                    M.DefaultWeapon = class<Weapon>(
                        DynamicLoadObject(M.DefaultWeaponName, class'Class'));
                }
                if (MutInstaGib(M) != None)
                {
                    MutInstaGib(M).WeaponName = ClassOverrides[i].NETClass.Name;
                    MutInstaGib(M).WeaponString = M.DefaultWeaponName;
                }
            }
            break;
        }
    }
}

function ApplyClassOverridesToWeaponBase(xWeaponBase B)
{
    local int i;

    for (i = 0; i < ClassOverrides.Length; ++i)
    {
        if (B.WeaponType == ClassOverrides[i].TargetClass)
        {
            if (ClassOverrides[i].NETClass != None && IsWeaponEnabled(ClassOverrides[i].TargetClass))
            {
                B.WeaponType = ClassOverrides[i].NETClass;
            }
            break;
        }
    }
}

function ApplyClassOverridesToWeaponPickup(WeaponPickup P)
{
    local int i;

    for (i = 0; i < ClassOverrides.Length; ++i)
    {
        if (P.InventoryType == ClassOverrides[i].TargetClass)
        {
            if (ClassOverrides[i].NETClass != None && IsWeaponEnabled(ClassOverrides[i].TargetClass))
            {
                P.InventoryType = ClassOverrides[i].NETClass;
            }
            break;
        }
    }
}

function ApplyClassOverridesToWeaponLocker(WeaponLocker L)
{
    local int i;
    local int j;

    for (i = 0; i < L.Weapons.Length; ++i)
    {
        for (j = 0; j < ClassOverrides.Length; ++j)
        {
            if (L.Weapons[i].WeaponClass == ClassOverrides[j].TargetClass)
            {
                if (ClassOverrides[j].NETClass != None && IsWeaponEnabled(ClassOverrides[j].TargetClass))
                {
                    L.Weapons[i].WeaponClass = ClassOverrides[j].NETClass;
                }
                break;
            }
        }
    }
}

final function float GetAverageDeltaTime()
{
    return AvgDT;
}

final function float GetCompensationLimit()
{
    return (LagCompensationLimit * Level.TimeDilation) * 0.001;
}

final function float GetPingSpikeTolerance()
{
    return (PingSpikeTolerance * Level.TimeDilation) * 0.001;
}

final function bool IsReasonableBAS(Vector BASStart,
                                    Rotator BASAim,
                                    Vector CurrentStart,
                                    Rotator CurrentAim,
                                    optional Pawn FiringPawn)
{
    local Vector Diff;
    local HxNTPawnTracker Tracker;

    if ((Vector(BASAim) dot Vector(CurrentAim)) < AngleErrorTolerance)
        return false;
    Diff = BASStart - CurrentStart;
    if ((Diff dot Diff) <= float(LocationErrorTolerance * LocationErrorTolerance))
        return true;
    if (FiringPawn != None)
    {
        // Movement and fire RPCs need not arrive at the same point in the pawn's history.
        Tracker = FindPawnTracker(FiringPawn);
        if (Tracker != None)
            return Tracker.IsNearHistory(FiringPawn.Location + Diff, LocationErrorTolerance);
    }
    return false;
}

static final function bool IsTracked(Actor A)
{
    return A.IsA('xPawn') || (A.IsA('Vehicle') && Vehicle(A).Driver != None)
        || A.IsA('HxNet_ShockProjectile');
}

static final function DisableCollision(Actor A)
{
    A.bCollideWorld = false;
    A.SetCollision(false, false);
}

static final function RestoreCollision(Actor A)
{
    if (A != None)
    {
        A.bCollideWorld = A.default.bCollideWorld;
        A.SetCollision(A.default.bCollideActors, A.default.bBlockActors);
    }
}

static final function ForwardProjectileLifeSpan(Projectile P, float CompensationTime, float Counter)
{
    // TODO: This right here is one of the arguments for forwarding only half ping.
    // We subtract half ping from the life-span instead of full ping because the server did a full
    // ping forward + the natural delay of half ping for the projectile to reach the client.
    // So we're effectively forwarding space by full ping and time by half ping.
    CompensationTime = CompensationTime / 2.0;
    if (P.LifeSpan > 0.0)
    {
        P.LifeSpan = FMax(FMin(0.05, P.LifeSpan), P.LifeSpan - CompensationTime);
    }
    if (P.TimerRate > 0.0 && !P.bTimerLoop)
    {
        P.SetTimer(P.TimerRate - Counter, false);
    }
}

static final function bool ForwardProjectileTimer(Projectile P, float TimeStep, out float Counter)
{
    if (P.TimerRate > 0.0)
    {
        Counter += TimeStep;
        if (Counter >= P.TimerRate)
        {
            P.Timer();
            Counter = 0.0;
            if (!P.bTimerLoop || P.TimerRate == 0.0)
            {
                P.SetTimer(0.0, false);
            }
            return true;
        }
    }
    return false;
}

static final function bool SwitchToZeroCollision(Weapon W, Actor Hit, Vector Start, Vector End)
{
    local Actor OtherHit;
    local Vector HitLocation;
    local Vector HitNormal;
    local Vector Range;

    if (Hit.bBlockZeroExtentTraces
        && (Hit.StaticMesh == None
            || (StaticMeshActor(Hit) != None && !StaticMeshActor(Hit).bExactProjectileCollision)))
    {
        return false;
    }
    Range = Normal(Start - End) * 100.0;
    OtherHit = W.Trace(HitLocation, HitNormal, Start + Range, End, true);
    if (OtherHit == None)
    {
        OtherHit = W.Trace(HitLocation, HitNormal, End, Start + Range, true);
    }
    else
    {
        OtherHit = W.Trace(HitLocation, HitNormal, End, HitLocation, true);
    }
    return OtherHit == None;
}

static final function Vector GetClearance(Vector HitNormal,
                                          Vector Direction,
                                          float Clearance,
                                          float Limit)
{
    local float Ratio;

    Ratio = Abs(Direction Dot HitNormal);
    Limit = 1 / Limit;
    if (Ratio < Limit)
    {
        return Direction * Limit;
    }
    return Direction * (Clearance / Ratio);
}

defaultproperties
{
    FriendlyName="HexedNET"
    Description="Provides lag compensation for official weapons."
    bAddToServerPackages=true
    GroupName="NewNet"
    ClassOverrides(0)=(TargetClass=class'AssaultRifle',NETClass=class'HxNet_AssaultRifle')
    ClassOverrides(1)=(TargetClass=class'BioRifle',NETClass=class'HxNet_BioRifle')
    ClassOverrides(2)=(TargetClass=class'ShockRifle',NETClass=class'HxNet_ShockRifle')
    ClassOverrides(3)=(TargetClass=class'LinkGun',NETClass=class'HxNet_LinkGun')
    ClassOverrides(4)=(TargetClass=class'MiniGun',NETClass=class'HxNet_MiniGun')
    ClassOverrides(5)=(TargetClass=class'FlakCannon',NETClass=class'HxNet_FlakCannon')
    ClassOverrides(6)=(TargetClass=class'RocketLauncher',NETClass=class'HxNet_RocketLauncher')
    ClassOverrides(7)=(TargetClass=class'SniperRifle',NETClass=class'HxNet_SniperRifle')
    ClassOverrides(8)=(TargetClass=class'ClassicSniperRifle',NETClass=class'HxNet_ClassicSniperRifle')
    ClassOverrides(9)=(TargetClass=class'SuperShockRifle',NETClass=class'HxNet_SuperShockRifle')
    ClassOverrides(10)=(TargetClass=class'ZoomSuperShockRifle',NETClass=class'HxNet_ZoomSuperShockRifle')
    PingFrequency=2.0
    LagCompensationLimit=300
    ProjectileCompensationLimit=75
    MaxCollisionCheckRate=120
    LocationErrorTolerance=36
    AngleErrorTolerance=-0.5
    bForceStartFireRPCs=true
    bClientSideCollisions=true
    PingSpikeTolerance=48
    bRubberbandingFix=false
    bLinkMeshes=true
}
