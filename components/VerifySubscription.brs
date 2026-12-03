' VerifySubscription — check purchases, Enhanced Subscription Recovery (RP 4.5)

sub VerifySubscription()
    m.top.isSubscribed = false
    m.recoveryInGrace = false

    ' Fallback: if ChannelStore never responds, still route after splash
    m.subCheckTimer = CreateObject("roSGNode", "Timer")
    m.subCheckTimer.duration = 8
    m.subCheckTimer.repeat = false
    m.subCheckTimer.observeField("fire", "onSubscriptionCheckTimeout")
    m.subCheckTimer.control = "start"

    m.global.AddField("channelStorecheck", "node", false)
    m.global.channelStorecheck = CreateObject("roSGNode", "ChannelStore")
    m.global.channelStorecheck.ObserveField("purchases", "onGetAllPurchasesForChecking")
    m.global.channelStorecheck.command = "getAllPurchases"
end sub

sub onSubscriptionCheckTimeout()
    if m.global.launchRoutePending = true
        m.top.isSubscribed = false
        OnSubscriptionCheckFinished()
    end if
end sub

sub OnSubscriptionCheckFinished()
    if m.subCheckTimer <> invalid
        m.subCheckTimer.control = "stop"
        m.subCheckTimer.unobserveField("fire")
    end if
    if m.global.launchRoutePending = true
        m.global.launchRoutePending = false
        scene = m.top.getScene()
        if scene <> invalid
            scene.callFunc("RouteOnLaunch")
        end if
    end if
end sub

sub onGetAllPurchasesForChecking(event as Object)
    m.global.channelStorecheck.UnobserveField("purchases")
    purchases = event.GetData()
    datetime = CreateObject("roDateTime")
    utimeNow = datetime.AsSeconds()

    if purchases = invalid or purchases.GetChildCount() = 0
        m.top.isSubscribed = false
        OnSubscriptionCheckFinished()
        return
    end if

    allPurchases = purchases.GetChildren(-1, 0)
    for each purchase in allPurchases
        if IsActiveSubscriptionProduct(purchase.code)
            datetime.FromISO8601String(purchase.expirationDate)
            utimeExpire = datetime.AsSeconds()

            ' Enhanced recovery states (legacy inDunning / status)
            inDunning = false
            if purchase.inDunning <> invalid
                inDunning = (purchase.inDunning = "true" or purchase.inDunning = true)
            end if

            billingState = ""
            if purchase.billingPlan <> invalid and purchase.billingPlan.state <> invalid
                billingState = LCase(purchase.billingPlan.state.ToStr())
            end if

            isInGrace = inDunning or billingState = "ingraceperiod" or billingState = "in_grace_period"
            isOnHold = billingState = "onhold" or billingState = "on_hold"

            if utimeExpire > utimeNow and not isOnHold
                m.top.isSubscribed = true
                m.recoveryInGrace = isInGrace
                if isInGrace
                    StartSubscriptionRecovery(true)
                else
                    OnSubscriptionCheckFinished()
                end if
                return
            else if isInGrace
                ' Still entitled during 3-day grace
                m.top.isSubscribed = true
                m.recoveryInGrace = true
                StartSubscriptionRecovery(true)
                return
            else if isOnHold or inDunning
                ' On hold — show recovery dialog without Continue Watching
                m.top.isSubscribed = false
                StartSubscriptionRecovery(false)
                return
            end if
        end if
    end for

    m.top.isSubscribed = false
    OnSubscriptionCheckFinished()
end sub

' RP 4.5 — ChannelStore DoRecovery
sub StartSubscriptionRecovery(allowContinueWatching as Boolean)
    m.store = CreateObject("roSGNode", "ChannelStore")
    m.store.observeField("requestStatus", "onDoRecoveryStatus")

    request = {}
    request.command = "DoRecovery"
    request.context = { id: "DoRecovery_1" }
    if allowContinueWatching
        request.params = { recoveryContext: "playback" }
    end if
    m.store.request = request
end sub

sub onDoRecoveryStatus()
    requestStatus = m.store.requestStatus
    m.store.unobserveField("requestStatus")

    if requestStatus = invalid
        OnSubscriptionCheckFinished()
        return
    end if

    ' After recovery dialog, re-check entitlement via getAllPurchases
    if requestStatus.status = 1 and requestStatus.result <> invalid
        recoveryStatus = requestStatus.result.recoveryStatus
        ' 1 = none in recovery, 2 = still in recovery, 3 = canceled
        if recoveryStatus = 3
            m.top.isSubscribed = false
        end if
    end if

    OnSubscriptionCheckFinished()
end sub
