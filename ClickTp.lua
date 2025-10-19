--]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

-- ═══════════════════════════════════════════════════════════
-- SETTINGS
-- ═══════════════════════════════════════════════════════════

local Settings = {
    maxDistance = math.huge, -- Max TP distance (math.huge for unlimited)
    showMarker = true,
    showBeam = true,
    teleportDelay = 0.15, -- Animation time
    safetyCheck = true, -- Prevent void TP
    markerHeight = 0.25, -- Height above ground
    
    -- Mobile specific
    mobileButtonSize = 80, -- Touch button size
    showDistanceLabel = true,
}

local Colors = {
    markerValid = Color3.fromRGB(100, 255, 100),
    markerInvalid = Color3.fromRGB(255, 100, 100),
    beam = Color3.fromRGB(0, 200, 255),
    particle = Color3.fromRGB(100, 200, 255),
    tool = Color3.fromRGB(0, 170, 255)
}

-- ═══════════════════════════════════════════════════════════
-- STATE MANAGEMENT
-- ═══════════════════════════════════════════════════════════

local State = {
    tool = nil,
    equipped = false,
    marker = nil,
    beam = nil,
    beamParts = {},
    currentTarget = nil,
    isTeleporting = false,
    updateConnection = nil,
    distanceLabel = nil
}

-- ═══════════════════════════════════════════════════════════
-- UTILITY FUNCTIONS
-- ═══════════════════════════════════════════════════════════

local function getCharacter()
    return player.Character
end

local function getRootPart()
    local char = getCharacter()
    return char and char:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid()
    local char = getCharacter()
    return char and char:FindFirstChildOfClass("Humanoid")
end

local function isValidPosition(position)
    if not Settings.safetyCheck then return true end
    
    -- Check if position is in void
    if position.Y < workspace.FallenPartsDestroyHeight + 10 then
        return false
    end
    
    -- Check reasonable bounds
    if position.Y > 10000 or position.Y < -10000 then
        return false
    end
    
    return true
end

local function getDistance(pos1, pos2)
    return (pos1 - pos2).Magnitude
end

local function formatDistance(distance)
    if distance < 1 then
        return "< 1m"
    elseif distance > 1000 then
        return string.format("%.1fkm", distance / 1000)
    else
        return string.format("%.0fm", distance)
    end
end

-- ═══════════════════════════════════════════════════════════
-- VISUAL EFFECTS
-- ═══════════════════════════════════════════════════════════

local function createMarker()
    -- Main marker part
    local marker = Instance.new("Part")
    marker.Name = "TPMarker"
    marker.Size = Vector3.new(5, 0.5, 5)
    marker.Anchored = true
    marker.CanCollide = false
    marker.Material = Enum.Material.Neon
    marker.Color = Colors.markerValid
    marker.Transparency = 0.3
    marker.Parent = workspace
    
    -- Add cylinder mesh for round shape
    local mesh = Instance.new("SpecialMesh")
    mesh.MeshType = Enum.MeshType.Cylinder
    mesh.Parent = marker
    
    -- Rotate to be flat
    marker.Orientation = Vector3.new(0, 0, 90)
    
    -- Pulsing animation
    local pulseTween = TweenService:Create(marker, 
        TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
        {Size = Vector3.new(6, 0.5, 6), Transparency = 0.1}
    )
    pulseTween:Play()
    
    -- Particle effect
    local particle = Instance.new("ParticleEmitter")
    particle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
    particle.Rate = 25
    particle.Lifetime = NumberRange.new(0.5, 1)
    particle.Speed = NumberRange.new(2, 5)
    particle.SpreadAngle = Vector2.new(180, 180)
    particle.Color = ColorSequence.new(Colors.particle)
    particle.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0),
        NumberSequenceKeypoint.new(1, 1)
    })
    particle.Size = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.5),
        NumberSequenceKeypoint.new(1, 0)
    })
    particle.Parent = marker
    
    -- Distance label (BillboardGui)
    if Settings.showDistanceLabel then
        local billboard = Instance.new("BillboardGui")
        billboard.Size = UDim2.new(0, 100, 0, 40)
        billboard.StudsOffset = Vector3.new(0, 3, 0)
        billboard.AlwaysOnTop = true
        billboard.Parent = marker
        
        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, 0, 1, 0)
        label.BackgroundTransparency = 0.3
        label.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
        label.TextColor3 = Color3.fromRGB(255, 255, 255)
        label.TextStrokeTransparency = 0.5
        label.Font = Enum.Font.GothamBold
        label.TextSize = 18
        label.Text = "0m"
        label.Parent = billboard
        
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 8)
        corner.Parent = label
        
        State.distanceLabel = label
    end
    
    return marker
end

local function createBeam(from, to)
    -- Start attachment
    local startAttachment = Instance.new("Attachment")
    startAttachment.Name = "BeamStart"
    startAttachment.Parent = from
    
    -- End part
    local endPart = Instance.new("Part")
    endPart.Name = "BeamEnd"
    endPart.Size = Vector3.new(0.1, 0.1, 0.1)
    endPart.Transparency = 1
    endPart.CanCollide = false
    endPart.Anchored = true
    endPart.Position = to
    endPart.Parent = workspace
    
    local endAttachment = Instance.new("Attachment")
    endAttachment.Name = "BeamEnd"
    endAttachment.Parent = endPart
    
    -- Create beam
    local beam = Instance.new("Beam")
    beam.Name = "TPBeam"
    beam.Attachment0 = startAttachment
    beam.Attachment1 = endAttachment
    beam.Color = ColorSequence.new(Colors.beam)
    beam.Width0 = 0.8
    beam.Width1 = 0.8
    beam.FaceCamera = true
    beam.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.3),
        NumberSequenceKeypoint.new(0.5, 0.6),
        NumberSequenceKeypoint.new(1, 0.3)
    })
    beam.Texture = "rbxasset://textures/particles/sparkles_main.dds"
    beam.TextureSpeed = 2
    beam.TextureLength = 4
    beam.Parent = from
    
    return {
        beam = beam,
        endPart = endPart,
        startAttachment = startAttachment,
        endAttachment = endAttachment
    }
end

local function createTeleportEffect(position)
    -- Effect part
    local effectPart = Instance.new("Part")
    effectPart.Name = "TPEffect"
    effectPart.Size = Vector3.new(1, 1, 1)
    effectPart.Transparency = 1
    effectPart.CanCollide = false
    effectPart.Anchored = true
    effectPart.Position = position
    effectPart.Parent = workspace
    
    -- Burst particles
    local particle = Instance.new("ParticleEmitter")
    particle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
    particle.Rate = 0
    particle.Lifetime = NumberRange.new(0.5, 1)
    particle.Speed = NumberRange.new(8, 15)
    particle.SpreadAngle = Vector2.new(180, 180)
    particle.Color = ColorSequence.new(Colors.particle)
    particle.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0),
        NumberSequenceKeypoint.new(1, 1)
    })
    particle.Size = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 1.5),
        NumberSequenceKeypoint.new(1, 0)
    })
    particle.Parent = effectPart
    
    -- Emit burst
    particle:Emit(30)
    
    -- Cleanup
    game:GetService("Debris"):AddItem(effectPart, 2)
    
    -- Ring effect
    local ring = Instance.new("Part")
    ring.Size = Vector3.new(0.5, 0.5, 0.5)
    ring.Transparency = 0.3
    ring.Material = Enum.Material.Neon
    ring.Color = Colors.beam
    ring.CanCollide = false
    ring.Anchored = true
    ring.Position = position
    ring.Orientation = Vector3.new(0, 0, 90)
    ring.Parent = workspace
    
    local mesh = Instance.new("SpecialMesh")
    mesh.MeshType = Enum.MeshType.Cylinder
    mesh.Parent = ring
    
    -- Expand ring
    local expandTween = TweenService:Create(ring,
        TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        {Size = Vector3.new(12, 0.5, 12), Transparency = 1}
    )
    expandTween:Play()
    
    game:GetService("Debris"):AddItem(ring, 0.5)
end

-- ═══════════════════════════════════════════════════════════
-- TELEPORT FUNCTION
-- ═══════════════════════════════════════════════════════════

local function teleportTo(position)
    if State.isTeleporting then return end
    
    local rootPart = getRootPart()
    local humanoid = getHumanoid()
    if not rootPart or not humanoid then return end
    
    -- Validate position
    if not isValidPosition(position) then
        warn("⚠ Cannot teleport there!")
        return
    end
    
    -- Check distance
    local distance = getDistance(rootPart.Position, position)
    if distance > Settings.maxDistance then
        warn("⚠ Too far! Max: " .. Settings.maxDistance .. "m")
        return
    end
    
    State.isTeleporting = true
    
    -- Create effect at start position
    createTeleportEffect(rootPart.Position)
    
    -- Teleport with animation
    if Settings.teleportDelay > 0 then
        local startPos = rootPart.Position
        local startTime = tick()
        local duration = Settings.teleportDelay
        
        local connection
        connection = RunService.Heartbeat:Connect(function()
            local elapsed = tick() - startTime
            local alpha = math.min(elapsed / duration, 1)
            
            -- Smooth interpolation
            local currentPos = startPos:Lerp(position, alpha)
            
            -- Keep character upright
            local lookAt = (position - startPos).Unit
            if lookAt.Magnitude > 0 then
                rootPart.CFrame = CFrame.new(currentPos, currentPos + Vector3.new(lookAt.X, 0, lookAt.Z))
            else
                rootPart.CFrame = CFrame.new(currentPos)
            end
            
            if alpha >= 1 then
                connection:Disconnect()
                State.isTeleporting = false
                
                -- Effect at destination
                createTeleportEffect(position)
            end
        end)
    else
        -- Instant teleport
        rootPart.CFrame = CFrame.new(position)
        createTeleportEffect(position)
        State.isTeleporting = false
    end
end

-- ═══════════════════════════════════════════════════════════
-- MARKER UPDATE
-- ═══════════════════════════════════════════════════════════

local function getMouseTarget()
    local mouseLocation = UserInputService:GetMouseLocation()
    
    -- Create ray from camera through mouse
    local unitRay = camera:ScreenPointToRay(mouseLocation.X, mouseLocation.Y)
    
    -- Raycast setup
    local raycastParams = RaycastParams.new()
    raycastParams.FilterType = Enum.RaycastFilterType.Exclude
    raycastParams.FilterDescendantsInstances = {
        getCharacter(),
        State.marker,
        workspace:FindFirstChild("BeamEnd")
    }
    
    -- Perform raycast
    local rayResult = workspace:Raycast(
        unitRay.Origin,
        unitRay.Direction * 1000,
        raycastParams
    )
    
    return rayResult
end

local function updateMarker()
    if not State.equipped or not Settings.showMarker then
        return
    end
    
    local rayResult = getMouseTarget()
    
    if rayResult then
        local targetPos = rayResult.Position
        State.currentTarget = targetPos
        
        -- Create marker if needed
        if not State.marker then
            State.marker = createMarker()
        end
        
        -- Update marker position
        State.marker.Position = targetPos + Vector3.new(0, Settings.markerHeight, 0)
        
        -- Check validity
        local rootPart = getRootPart()
        local isValid = true
        local distance = 0
        
        if rootPart then
            distance = getDistance(rootPart.Position, targetPos)
            isValid = isValidPosition(targetPos) and distance <= Settings.maxDistance
        end
        
        -- Update marker color
        State.marker.Color = isValid and Colors.markerValid or Colors.markerInvalid
        
        -- Update distance label
        if State.distanceLabel then
            State.distanceLabel.Text = formatDistance(distance)
            State.distanceLabel.BackgroundColor3 = isValid and Colors.markerValid or Colors.markerInvalid
        end
        
        -- Update beam
        if Settings.showBeam and rootPart then
            if not State.beam then
                State.beam = createBeam(rootPart, targetPos)
            else
                State.beam.endPart.Position = targetPos
            end
        end
    else
        -- No valid target
        State.currentTarget = nil
    end
end

local function cleanupVisuals()
    if State.marker then
        State.marker:Destroy()
        State.marker = nil
    end
    
    if State.beam then
        State.beam.beam:Destroy()
        State.beam.endPart:Destroy()
        State.beam.startAttachment:Destroy()
        State.beam.endAttachment:Destroy()
        State.beam = nil
    end
    
    State.distanceLabel = nil
end

-- ═══════════════════════════════════════════════════════════
-- TOOL CREATION
-- ═══════════════════════════════════════════════════════════

local function createTool()
    -- Create tool
    local tool = Instance.new("Tool")
    tool.Name = "🎯 Click TP"
    tool.RequiresHandle = true
    tool.CanBeDropped = false
    tool.ManualActivationOnly = false
    
    -- Create handle (visual part)
    local handle = Instance.new("Part")
    handle.Name = "Handle"
    handle.Size = Vector3.new(1, 1, 3)
    handle.Material = Enum.Material.Neon
    handle.Color = Colors.tool
    handle.CanCollide = false
    handle.Parent = tool
    
    -- Add mesh for cool look
    local mesh = Instance.new("SpecialMesh")
    mesh.MeshType = Enum.MeshType.Sphere
    mesh.Scale = Vector3.new(0.8, 0.8, 1.2)
    mesh.Parent = handle
    
    -- Add particles to handle
    local handleParticle = Instance.new("ParticleEmitter")
    handleParticle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
    handleParticle.Rate = 10
    handleParticle.Lifetime = NumberRange.new(0.3, 0.6)
    handleParticle.Speed = NumberRange.new(1, 2)
    handleParticle.SpreadAngle = Vector2.new(45, 45)
    handleParticle.Color = ColorSequence.new(Colors.tool)
    handleParticle.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.5),
        NumberSequenceKeypoint.new(1, 1)
    })
    handleParticle.Size = NumberSequence.new(0.3)
    handleParticle.Parent = handle
    
    -- Glow effect
    local pointLight = Instance.new("PointLight")
    pointLight.Color = Colors.tool
    pointLight.Brightness = 2
    pointLight.Range = 8
    pointLight.Parent = handle
    
    return tool
end

-- ═══════════════════════════════════════════════════════════
-- TOOL EVENT HANDLERS
-- ═══════════════════════════════════════════════════════════

local function onEquipped()
    State.equipped = true
    print("✓ Click TP equipped! Tap/Click to teleport")
    
    -- Start update loop
    State.updateConnection = RunService.RenderStepped:Connect(updateMarker)
end

local function onUnequipped()
    State.equipped = false
    print("✗ Click TP unequipped")
    
    -- Stop update loop
    if State.updateConnection then
        State.updateConnection:Disconnect()
        State.updateConnection = nil
    end
    
    -- Clean up visuals
    cleanupVisuals()
end

local function onActivated()
    if not State.equipped or not State.currentTarget then
        return
    end
    
    teleportTo(State.currentTarget)
end

-- ═══════════════════════════════════════════════════════════
-- INITIALIZE TOOL
-- ═══════════════════════════════════════════════════════════

local function setupTool()
    -- Wait for character
    local character = getCharacter()
    if not character then
        player.CharacterAdded:Wait()
        character = getCharacter()
    end
    
    -- Wait for backpack
    local backpack = player:WaitForChild("Backpack")
    
    -- Remove old tool if exists
    local oldTool = backpack:FindFirstChild("🎯 Click TP")
    if oldTool then
        oldTool:Destroy()
    end
    
    -- Create new tool
    State.tool = createTool()
    
    -- Connect events
    State.tool.Equipped:Connect(onEquipped)
    State.tool.Unequipped:Connect(onUnequipped)
    State.tool.Activated:Connect(onActivated)
    
    -- Add to backpack
    State.tool.Parent = backpack
    
    print("✓ Click TP Tool added to backpack!")
end

-- ═══════════════════════════════════════════════════════════
-- CHARACTER RESPAWN HANDLER
-- ═══════════════════════════════════════════════════════════

player.CharacterAdded:Connect(function()
    task.wait(1)
    
    -- Clean up old visuals
    cleanupVisuals()
    
    -- Reset state
    State.equipped = false
    State.isTeleporting = false
    
    if State.updateConnection then
        State.updateConnection:Disconnect()
        State.updateConnection = nil
    end
    
    -- Recreate tool
    setupTool()
end)

-- ═══════════════════════════════════════════════════════════
-- INITIAL SETUP
-- ═══════════════════════════════════════════════════════════

setupTool()

-- ═══════════════════════════════════════════════════════════
-- LOAD MESSAGE
-- ═══════════════════════════════════════════════════════════

print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
print("✓ Mobile Click Teleport Tool loaded! Made by Tansin and Tabex!")
print("")
print("📱 How to use:")
print("   1. Equip the '🎯 Click TP' tool")
print("   2. Tap/Click anywhere to teleport")
print("   3. Unequip to deactivate")
print("")
print("⚙ Settings:")
print("   • Max Distance: " .. Settings.maxDistance .. "m")
print("   • Safety Check: " .. tostring(Settings.safetyCheck))
print("   • Animation: " .. Settings.teleportDelay .. "s")
print("")
print("✨ Works on PC and Mobile!")
print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
