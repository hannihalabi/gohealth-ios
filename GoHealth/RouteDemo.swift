#if DEBUG
import Foundation

/**
 Test data for Distans: real streets and rails in Stockholm, moved along at the pace of each way of moving, with red
 lights, stops and the shiver of a phone's positions. The app's test account shows days made of them, and the tests run the
 recognition on them. Map data © OpenStreetMap contributors, ODbL (openstreetmap.org/copyright).
 */
enum RouteDemo {
    enum Line: String, CaseIterable {
        case odenplanSlussen = #"gleiJ_idmBEcBRA?S[yBvJiJIk@Fy@jA{Gb@cA_AyFUa@WkBpDqDm@oDZa@QmAxCuCuBcMTUAMqCgPTYpAaFVc@W{@jEiFcAmDAs@c@iB@QJ??o@ZA|AaN^CRi@QMPLBo@hBaA~@cBfACXQr@h@Rb@Pw@xCxBrBSP~AHKDv@d@G?KzI{@DjBnBOLtCh@WLJzFuCFj@JFHbAT\Bj@|@]@YLIPgC`EsBLRBb@r@g@jFv@z@^rFgHbAiBrCuCdD[zIhCxDdDx@`@\EfDtC|@|@JbAv@_@BZXAhAa@JjBh@SGQS@"#
        case slussenHornstull = #"{y`iJawhmBRAFPi@Rb@tGGBBZmB~@`@`F}Ap@R~CIhARZqBp@OfD[z@K`Cc@K_@|RCnIf@@Nb@V?@pURhAXLjEJtBw@BO|@k@Nt@fAi@DJxCje@ELJbBJBxAdUCtAHpAzBz\PxAxCde@?Po@XGYYHJz@"#
        case djurgarden = #"sfciJwwlmBPt[e@AYs[@mDlAMTR`DgBdAy@rKqM^CBMUiMm@iGC_Bk@uEu@qD}AkMCuCFiDv@yHMwCBsCHKZkC?gCLwAAcBSyCMsE\aBrCuD~@s@|@oAAu@`@Kz@uBp@g@\FxAzA|AHnBzBl@PfCmBnAuAX`DPWtCtDZLdDxCbG?T@HRRhD`@rAMvBLwBMWgA\EeAKq@c@g@e@A}@pBe@ZaCIcAvAe@\p@hDHnBIvBQz@URaAVGZ^jUs@pRgBtPKGq@~G_@c@UlCu@pCQ\kEhDiDvBiAU{DaBMMC[YDCl@_@BsKpMgF`DUSmALAlDXr[d@@Qu["#
        case malarstrand = #"ukbiJ}aemBrAWJpAPh@z@zSNbXh@??zTINo@pHSdGm@jEEpAStAY`EQbAgAhKAvDc@rDG|Aa@xC[xG{@zGd@b@n@L|AhDx@rCv@`Ap@tAh@rALn@JxBq@xAqAbAE`DHBC`@j@`@ChBWKVJBiBk@a@Ba@UGq@`@OCi@lBk@i@[LSo@cA~Aa@Na@IwOuK]k@E}HU{NI[?mAY@"#
        case haga = #"gleiJ_idmBCi@I@Gd@Q@KaAC}BgUnUWTGKyOzOERa@eASVwAy@]AMdBiIzLeClFY\k@e@aAMQJoArByEpKe@LqD[s@Ze@bAyA|A}@Fg@_@]cA{DwGi@]]rAaAnAcAxB@rBU`B[IZHTaBAsBbAyB`AoA\sAh@\zDvG\bAf@^|@GxA}Ad@cAr@[pDZd@MxEqKnAsBPK`ALj@d@X]dCmFhI{LLeB\@vAx@RWHFfAvEjEgEHb@JELVA`BfAzGAh@@i@HDJa@jC{@Lm@EqDZI?_@\gAdAkAEWn@o@EUfHuHRArCcDtCiC@a@ZC\g@E{DO@?M"#
        case langholmen = #"wb`iJogamBPxAkF|BPhAILNBqBfAEnDe@R@NYL@NyClAP|J_@BDhAcIn@J`K{AOzANQaO`@ADyAQqDRc@o@oI@}AIkBMc@[SUKA\MeEjCiADXPSl@xBNlAd@Lp@bALhBLZpEeBxE_C~AeAGaAxAi@Jz@"#
        case karlberg = #"gleiJ_idmB?LNADzD|@_AVlAbNl|@LV|@vFDh@Cd@d@ZDVMdAxOnLy@rINVC\MGBUMIaDf]cBfNHRISbBgN`Dg]LHCTLFB]OWx@sIyOoLLeACy@JaBQMmA}II@b@_BB}Bb@cCCoBiAoLmBsL{BtBoAw@[uAa@`@sCqQEK}@~@E{DO@?M"#
        case strandvagen = #"m}biJw}emBX]{@uDi@oAWe@]Fa@w@w@NyCkRUy@g@}Dt@sDg@iDMoMWiJtGaDP{AEo@^O_@NCk@U]IcAKGGk@JEw@uIeAkA\wAuDaCH]y@aArDgTnAqIQqSEcA_@OXPHIM{Sd@@Qu["#
        case vitaberg = #"{y`iJawhmBRAFP^W?c@KQz@aHd@}JKSYEn@yLrAeJTT|B_OJQzG_CJWnAe@HXb@OPi@zDwAFF`CiAPDPUnAc@CY`@MCaADPr@o@DqBbAQ`@cARQ~@b@|@yCQmAPcBXu@N{@ROHFtB~FELdB~HGN|D`RpCzRbAbNAhAMF@d@d@dALDMEe@eAAe@mBf@}YrLgFlBKKa@LqAt@HlA{DhBwDlAGG_HpCC[NIOiBy@JQ}BqA@eC~@"#
        case cykelKungsholmen = #"gleiJ_idmB?LNADzD]f@O@NhKJp@H`Gl@zf@zExCf@h@fJrErGvENAlG|E}@hJZr@jMnGzDpDr@dAlE`EVlAAsAJUt@EAg@@f@u@DKTj@h^FR`@HTABWpChBV@dJlGtB`CL`@NS@gAj@oDZM\Z|@wDbA{Bx^qe@tC{BlLkFfDw@nAm@j@_AnKwEENQ{APzADOjBq@EyCQg@MsAcEwo@xAmAF[KME}AT}KKcAuAqGkAiRMDCQFqA{Csd@vBy@oIerA_DpAe@eHh@SE]UL"#
        case bilNacka = #"}w`iJ_shmBArBD|@i@Tp@hKJb@IVuAh@IsAfb@_Q@_@qH_kAUop@bAeT`AyDlDmSP}CCaGHeJTkDnAuGzAqE|@oB~@eApAc@tADpAbArBtErAhBpA\fAQhAcAfAyCz@gG^mFNoF?cGsAmj@_AaQWgJ?{Cd@aPMgL[uEuAyIeCiNeA_K_@cJ}@od@YuIo@wIqCwWc@uHOqFAoEn@oL\mCpBeLhAcKT]|C_AJ`@N?\cAfG{Ex@?Ni@Iq@UMk@fAkAjA_@cDqDxBKcA"#
        case bussFridhemsplan = #"}w`iJ_shmBArBD|@i@Tp@hKJb@IV}Al@dI~qAjOz_CuGfEkHrD{DpAcJ|DoDtB}A`ByZt`@gBfC}BbFwAdC{@j@cAYoOiK[CGiLc@wJCmE"#
        case tagSundbyberg = #"{|hiJ_~tlBjEqTrAmF`Ogd@p@kCnBgGfAkE~@{G\mFLuFhA_}@XmLn@qk@d@uGrAgInBaGpAcC|AkBpB{@rG}@|Ak@tGsEdDaEfB}ClLyYvCgGjSiW`DwFnBmE`CsHpBoI~@cF`BoLlDe[|AaYvC_[l@sDjAwEdAcDjFiKnLoOfFkI"#
        // Only for the tests.
        case cykelSolna = #"}vhiJmyzlBg@mApDsIn@MJ[^MQqBW_AnAiC^kBhPgd@j@mCvA}KlA{DnCmG_@kAXsBp@yuAMwCUmAkBkR@mAc@qDs@iDDkAdAiCv@q@fBc@j@c@lAiDLs@rCgGpAaBhB{CzAaB|@_BLeB\@vAx@RWT`@NChd@}c@NQ@QdBcBZBOJZxB@dCO@?M?LNADzD|@_AJd@nd@qd@r@vE`@f@p@oC\k@z@zFTRbNeNV{@zA_BBe@o@gEvU{Sd@K|@kCHoD^qBxGgMJC~@vCH?rEiIfBmAjABr@YlBiBvAwBpBsHHoAK{BBeCNcAd@}ACm@`@{Az@yGj@RjE`ENhANGRfB|By@B`@h@SE]UL"#
        case tagBarkarby = #"k|biJyyemB}EnHaFjG_AbBwCzDkFhKeAbDaBzGu@vDgBpPq@rJc@bMa@jGeDh[aBnL_AbFqBnIaCrHoBlEaDvFkShWwCfGmLxYgB|CeD`EuGrE}Aj@sG|@qBz@}AjBqAbCoAjDm@zBeA`He@tGo@pk@YlLiA~|@MtFq@vIk@pDgAjEoBfGq@jCiNjb@iAdEyEzUcGdWcMxl@gA|IsArToAtJgElWgFp]sNh~@wD|TuLxu@mBnKwD~N{]zaAq@dC_GjPcBvFeFzNqGzPwGjOgHrM{BhDyY`^}k@lx@wFnIoCjFuB~EsBdGkEdO"#
        case bilKista = #"gmeiJyhdmBHxGkVfVqG\OWm@{Di@iBoDiTc@mEsAKg@J[rBKnEl@rXc@xDYhA_@|@s@|@_B~@uC|EaEfIgAhAgCx@u@v@_@~AUdGQ|AeAvDoG|N{@fCoIdPmBxC}EdFmJrG}BvBiChDyHnNiC~CgBpA{ChAoATcWzBiCt@cB~@mBbBqGhH_LfNqPjQiP|Ry]td@oE|G}BtE_FrMsArEeJl`@mAhEuBzFyQvd@kFnL_IxNyKnOaA~BkAbFi@vFOnKJxHn@lLxAfLjIvh@bBzLpB`KdBnFL~AS|Aw@jB{B~BYBe@_@a@LYr@c@fCm@`BoK`L{Ad@c@vBgDhE"#
        case bilSodertalje = #"wb`iJkgamByDjCoFhCMaAIuFdKkEi@aIxB{@jAfRbBe@d@NvMbZjAvB`]fg@rC`D|PlO`@p@|@z@`Al@tCvExGnN`BjFh@pChBdOdAzGbCzLtAzEhD`HlQjVhGhK~C`GzCfIbAdEj@jDtE~\bA`JXzFFtGcAjoCNnQt@zRpAfPnAdKla@nrCtBjLtAdFzCbJjAjCpIrOzHvLdEhFlEnDxMtGlGrEbDjD|DfGhC|FpCbIpHjXfLx_@jEpP~CjJnDdHfChDlPbPlIxJ~AhDnAjDdAlDlAdFr@dEbA~Hr@vLJpHE~GmBfc@K|G@jDPxGj@fHlArIrAzFjf@viBtCrIvEjIdDrDvDnCzGpDbDbD|BtDzC~HhArEf@xCx@lHpHbiAdAbKfBtKfCfKdAbDnXhq@nCxInB`JjInj@fC|LrDhLzCxGrD~FzBlCfErDfBbAhVrLhC|AhFrEvDzErCxEnDhIbB`FzArFlAzF`BfK~@rIn@|I\hJdDzuBnDbx@TjIPtUa@bg@BvGHlFh@fLz@xJxSrbBfBrPj@`MN~Mi@p]C~J\nMn@bIxAnKjI~_@bP|bAzFhZl@~FDjCElCy@nHeA~DyMlb@}AxGc@vCWzDC~DJpCTdCj@nDtDvNr@fFbBbXhArYh@rFhB`Ln@jG|BtNlFnX|AsBfRgNVdC"#
        case bussMorby = #"gmeiJyhdmBHxGkVfVqG\OWm@{Di@iBoDiTc@mEk@Iu@gAkBeMcA_NIcDKWk@a@iBhEgEjHkBrBiAZeAa@yNaPyAiA_C}@kBGcBXyDzB_BDoAo@sAeBq@Os@oESa@cAxAu@tEa@bAyCbE{DrDuDtAXeGl@Sd@gAVgAZz@[{@WfAe@fAm@RYdGmHzBiBJkD`CkGnCg@A]UaAcCwAs@s@rJIR_F`AcEdBoJvMsQ|QiA`BqFzJaCvCeBlAcCj@eCOgCcAyRyK}Bq@gCAcGz@gBAoLkCqAQoCLiBn@sCvByBlD_L|SoBlCkAbAwB`A}AVcEg@qAcA]gAAsAFk@V_@x@I^n@Hj@IpF@zJO`ABb@LPVIF_@KuC"#
        case tagFlemingsberg = #"k|biJyyemBdFaH`CqClOs\~BcDnBgBzJsFl[mNpBItBVdBv@pA~@zBdDrBpFzApFt@nE|Gjn@tGzu@j@zDv@dDhA`D|ApC|b@dl@jEpHfHdQfDzFtJbYpBxDxD~C`d@fZvHlEfA^p_@hEjDzAlCtBtFzFdCxDzDxH|DlJnFbP~ChIbBfEr@lA|BhCfBvAfArA~OrWtErD~QhL|DnBtA\xEXrF@`Eh@tBEdKwCtDg@nKx@jJpBvIrD~NdIbm@hb@dHhG|BpCxEjHtd@|w@rBbEnDpIfNta@jMxZjLn\~EfM~DjI|GlLfHpNrRh\"#

        /// The line's places, from Google's polyline format.
        var places: [Place] {
            var places: [Place] = [], latitude = 0, longitude = 0
            var bytes = rawValue.utf8.makeIterator()
            func next() -> Int? {
                var result = 0, shift = 0
                while let byte = bytes.next() {
                    result |= ((Int(byte) - 63) & 0x1f) << shift
                    shift += 5
                    if Int(byte) - 63 < 0x20 { return result & 1 == 1 ? ~(result >> 1) : result >> 1 }
                }
                return nil
            }
            while let north = next(), let east = next() {
                latitude += north
                longitude += east
                places.append(Place(latitude: Double(latitude) / 1e5, longitude: Double(longitude) / 1e5))
            }
            return places
        }
    }

    /// The same numbers every time for the same seed.
    struct Dice: RandomNumberGenerator {
        var state: UInt64
        init(_ seed: Int) { state = UInt64(seed + 1) &* 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
    }

    /// How a way of moving behaves: its speed in metres a second, how far between its stops and how long they are.
    struct Pace {
        var speed: Double
        var between: ClosedRange<Double>
        var dwell: ClosedRange<Double>
        /// The chance of having to stop there at all.
        var chance = 1.0

        static let foot = Pace(speed: 1.45, between: 300...900, dwell: 5...40, chance: 0.4)
        static let bicycle = Pace(speed: 5.2, between: 400...1_200, dwell: 8...40, chance: 0.4)
        static let bus = Pace(speed: 11, between: 280...520, dwell: 10...32)
        static let car = Pace(speed: 13, between: 350...900, dwell: 10...55, chance: 0.5)
        static let highway = Pace(speed: 28, between: 6_000...9_000, dwell: 10...20, chance: 0.2)
        static let train = Pace(speed: 27, between: 2_200...3_600, dwell: 25...50)
    }

    /// The phone's positions along a line: one about every ten metres, off by some metres, slower before a stop and in turns.
    static func positions(_ line: [Place], pace: Pace, from start: Date, accuracy: Double = 6, dice: inout Dice) -> [RoutePoint] {
        var points: [RoutePoint] = [], time = start, speed = 0.0
        var untilStop = Double.random(in: pace.between, using: &dice), sinceSent = 0.0
        // The error of a position hangs together with the one before it.
        var (east, north) = (0.0, 0.0)
        func send(_ place: Place) {
            east = east * 0.85 + Double.random(in: -accuracy...accuracy, using: &dice) * 0.4
            north = north * 0.85 + Double.random(in: -accuracy...accuracy, using: &dice) * 0.4
            let shrink = cos(place.latitude * .pi / 180)
            points.append(RoutePoint(time: time, place: Place(latitude: place.latitude + north / 111_195, longitude: place.longitude + east / (111_195 * shrink)),
                                     accuracy: accuracy + Double.random(in: 0...6, using: &dice)))
            sinceSent = 0
        }
        send(line[0])
        for index in 1..<line.count {
            let one = line[index - 1], two = line[index], long = one.distance(to: two)
            guard long > 0 else { continue }
            var corner = 0.0
            if index + 1 < line.count {
                let a = one.offset(to: two), b = two.offset(to: line[index + 1])
                corner = abs(atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y))
            }
            var done = 0.0
            while done < long {
                let step = min(5, long - done)
                done += step
                untilStop -= step
                // Brakes before a stop and before a corner.
                var limit = min(pace.speed, (2 * 1.1 * max(untilStop, 0) + 2).squareRoot())
                if corner > 0.5 { limit = min(limit, (2 * 1.1 * (long - done) + 16).squareRoot()) }
                speed = max(min((speed * speed + 2 * 1.0 * step).squareRoot(), limit), 0.8)
                time += step / speed
                sinceSent += step
                if sinceSent >= max(10, speed) { send(one.moved(toward: two, by: done / long)) }
                if untilStop <= 0 {
                    untilStop = Double.random(in: pace.between, using: &dice)
                    if Double.random(in: 0...1, using: &dice) < pace.chance {
                        time += Double.random(in: pace.dwell, using: &dice)
                        speed = 0
                    }
                }
            }
        }
        send(line[line.count - 1])
        return points
    }

    // MARK: The test account's days

    /// Thirty days of walks and rides up to now, read by the same rules as the phone's own positions. The first is today.
    static func days(now: Date, calendar: Calendar) -> [Date: [Trip]] {
        typealias Leg = (line: Line, back: Bool, mode: TravelMode)
        let plans: [[Leg]] = [
            [(.karlberg, false, .foot), (.tagSundbyberg, true, .train)],
            [(.haga, false, .foot)],
            [(.cykelKungsholmen, false, .bicycle), (.vitaberg, false, .foot)],
            [(.djurgarden, false, .foot)],
            [(.odenplanSlussen, true, .foot), (.bilNacka, false, .car), (.bilNacka, true, .car)],
            [(.malarstrand, false, .foot), (.langholmen, false, .foot)],
            [(.odenplanSlussen, false, .foot), (.bussFridhemsplan, false, .bus), (.malarstrand, true, .foot)],
            [(.djurgarden, true, .foot)],
            [(.slussenHornstull, false, .foot), (.cykelKungsholmen, true, .bicycle)],
        ]
        let today = calendar.startOfDay(for: now)
        var days: [Date: [Trip]] = [:]
        for back in 0..<30 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            let plan: [Leg] = back == 0
                ? [(.karlberg, false, .foot), (.tagSundbyberg, false, .train), (.strandvagen, false, .foot), (.bussFridhemsplan, false, .bus)]
                : plans[back % plans.count]
            var dice = Dice(back), points: [[RoutePoint]] = [], time = day.addingTimeInterval(7.4 * 3_600 + Double(back % 5) * 900)
            for leg in plan {
                let line = leg.back ? Array(leg.line.places.reversed()) : leg.line.places
                let pace: Pace = switch leg.mode { case .foot: .foot; case .bicycle: .bicycle; case .bus: .bus; case .train: .train; case .car: .car }
                points.append(positions(line, pace: pace, from: time, dice: &dice))
                time = points.last!.last!.time.addingTimeInterval(1_500)
            }
            var trips = zip(points, plan).compactMap { points, leg in Journeys.trip(points, mode: leg.mode) }
            if back == 0, let end = trips.last?.end {
                // Early in the day the same trips lie closer to now.
                let late = end.timeIntervalSince(now.addingTimeInterval(-240))
                trips = trips.map { trip in
                    var trip = trip
                    trip.start -= max(late, 0)
                    trip.end -= max(late, 0)
                    return trip
                }
                // One ride to put right: the bus could have been a car.
                trips[trips.count - 1].isSure = false
            }
            days[day] = trips
        }
        return days
    }
}
#endif
