class HxNTProjectileTracker extends HxNTActorTracker;

struct HxRoutePoint
{
    var Vector Location;
    var Vector Velocity;
    var float Radius;
    var float Timestamp;
};

var Actor Tracked;
var private array<HxRoutePoint> RoutePoints;
var private bool bFixLastPoint;

event Tick(float DeltaTime)
{
    local int i;

    if (bFixLastPoint)
    {
        i = RoutePoints.Length - 1;
        if (RoutePoints[i].Timestamp ~= Level.TimeSeconds)
        {
            RoutePoints[i].Location = Tracked.Location;
            RoutePoints[i].Velocity = Tracked.Velocity;
            RoutePoints[i].Radius = Tracked.CollisionRadius;
        }
        bFixLastPoint = false;
    }
}

function SetTracked(Actor T)
{
    Tracked = T;
    SetOwner(Tracked);
    StoreRoutePoint();
    bFixLastPoint = true;
}

// TODO: maybe move tracked to past location instead of using current location?
function Actor GetTracked(out Vector HitLocation)
{
    if (Tracked != None)
    {
        HitLocation = HitLocation + (Tracked.Location - Location);
    }
    return Tracked;
}

function StoreRoutePoint()
{
    local HxRoutePoint Point;

    Point.Location = Tracked.Location;
    Point.Velocity = Tracked.Velocity;
    Point.Radius = Tracked.CollisionRadius;
    Point.Timestamp = Level.TimeSeconds;
    RoutePoints[RoutePoints.Length] = Point;
}

function Rewind(float CompensationTime)
{
    if (SoftRewind(CompensationTime))
    {
        SetCollision(true);
    }
}

function bool SoftRewind(float CompensationTime)
{
    local float TargetTimestamp;
    local int Index;

    SetCollision(false);
    TargetTimestamp = Level.TimeSeconds - CompensationTime;
    if (RoutePoints.Length == 0 || TargetTimestamp < RoutePoints[0].Timestamp)
    {
        return false;
    }
    Index = FindLowerBound(TargetTimestamp);
    CompensationTime = FMax(
        0, (Level.TimeSeconds - RoutePoints[Index].Timestamp) - CompensationTime);
    SetLocation(RoutePoints[Index].Location + RoutePoints[Index].Velocity * CompensationTime);
    SetCollisionSize(RoutePoints[Index].Radius, RoutePoints[Index].Radius);
    return true;
}

function UndoRewind()
{
    SetCollision(false);
}

event Destroyed()
{
    if (MutHexedNET(Owner) != None)
    {
        MutHexedNET(Owner).RemoveProjectileTracker(Self);
    }
    RoutePoints.Remove(0, RoutePoints.Length);
    Super.Destroyed();
}

final function int FindLowerBound(float Timestamp)
{
    local int Result;
    local int Middle;
    local int Low;
    local int High;

    Result = 0;
    Low = 0;
    if (RoutePoints[Low].Timestamp <= Timestamp)
    {
        High = RoutePoints.Length - 1;
        while (Low <= High)
        {
            Middle = (Low + High) / 2;
            if (RoutePoints[Middle].Timestamp > Timestamp)
            {
                High = Middle - 1;
            }
            else
            {
                Result = Middle;
                Low = Middle + 1;
            }
        }
    }
    return Result;
}

defaultproperties
{
}
