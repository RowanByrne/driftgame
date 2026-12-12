--!strict
-- Config.TightHairpin: the touge hairpin whose legs run side by side, laid as a fixed shape
-- (features/tight-hairpins.md, T-329). Every number here is a starting value to tune with
-- the user in a lane.

return {
	-- THE TURN. 40 studs to the centre line, picked by the user from step 1's measurements
	-- (DECISIONS.md 2026-11-19): every car gets round it, sliding, about 34 studs/s at the
	-- apex. The one bend allowed under `Config.Spline.MinRadius`.
	Radius = 40, -- studs
	-- Studs of easing into and out of the half circle: far quicker than the road's
	-- `MaxCurvatureRate` (79 studs at this radius), so the turn is a turn and the legs stay
	-- close. The car was measured round this on the test pad (12) and the playground's (2).
	Ease = 24, -- studs

	-- WHERE. In place of a turnaround, now and then:
	-- the first not before `First` studs into the road, then one every `Every` studs at most
	-- often (so never within 1 500 of another), on a face at least `MinFaceSlope` steep, where
	-- the next leg's heading is within `ShortOfHalf` (degrees under, over) a half turn, the
	-- shape leaves the road no more than `MaxOff` off the mountain (fill in full, a cut scaled
	-- as a turnaround's is: `Spline.Ground.TurnMaxOff` / `TurnMaxCut`), and it is clear of old
	-- road. Anywhere else the ordinary hairpin is laid.
	First = { 1000, 3000 }, -- studs
	Every = { 4000, 6000 }, -- studs
	MinFaceSlope = 8, -- degrees
	-- NEVER ON THE FLAT (T-337, the user 2026-11-20: "they look weird when it's flat"): the
	-- mountain falls at least this much across the legs, from the leg in to the leg out where
	-- their side by side run starts. Of six seeds' 14 tight hairpins, the 9 kept fall 14 to 22
	-- degrees there; the 5 left out 3 to 12.
	MinFall = 14, -- degrees
	-- (up to 90 short since T-337: the leg out leaves by at most `DivergeDegrees`, and the road
	-- after the shape turns the rest onto the next leg)
	ShortOfHalf = { 10, 90 }, -- degrees
	-- ON A DESCENT (T-337, DECISIONS.md 2026-11-20) the leg across the face is planned to end in
	-- one: wherever its hairpin site is on a hillside at least `DescentFace` steep, with no
	-- other tight hairpin within `Gap` (`First` and `Every` are for the rest). The road starts
	-- the shape short of the leg's end by its lead and side by side run, so the turn lands
	-- where the survey put the hairpin; refused there, it carries on to lay the ordinary one.
	-- (on a descent the shape may leave the road `Range.TraverseTurnMaxOff` off h, as the
	-- ordinary hairpin there may, not `MaxOff`: over six seeds of 60 000 studs, 13 tight
	-- hairpins, every island still 43 degrees at most)
	DescentFace = 10, -- degrees
	Gap = 1500, -- studs
	-- (a cut counts in full too: a tight hairpin is laid where the face takes it, not in a trench)
	MaxOff = 20, -- studs (`Spline.Ground.TurnMaxOff`; a descent's: `Range.TraverseTurnMaxOff`)
	-- Climbs too, or descents only. Descents (2026-11-20): on seed 7 a climb's tight hairpin sent
	-- the rest of that climb into trenches (walled on both shoulders) and kept it off the fourth
	-- ridge, where the ordinary switchback does neither.
	OnClimbs = false,
	-- The legs' tarmac edges are never nearer each other than this (the tests' bar; the shape
	-- keeps `NeckGap` at the neck, more along the V).
	LegGap = 10, -- studs

	-- THE LOBE (DR-17, the user 2026-12-12 with a photo of a real one: "the in run and out run
	-- aligning very close to each other, but the hairpin itself has more of a lobe or teardrop
	-- shape"). At the neck, where the turn starts, the legs' tarmac edges are this far apart;
	-- the turn bulges out past them (each leg bends out first), and the inside of the bulge is
	-- the hairpin's fan (`Config.Road.FanTipMin`).
	-- (no nearer: at 14 the upper leg's ground reached 0.12 studs up under the lower leg's
	-- tarmac edge just past the neck, through `Ground`'s soft blend of the nearer roads)
	NeckGap = 18, -- studs
	-- The legs open away from the neck in a V this wide: the island between them widens as the
	-- height between them grows, so it stays a bank.
	Spread = 10, -- degrees

	-- THE LEGS. Straight and side by side for this long either side of the turn, then the leg
	-- out bends away from the leg in by the turn's extra (what the next leg's heading asks
	-- beyond a half turn), within these, and runs on until it is clear of the leg in.
	Parallel = 120, -- studs
	-- (no more than 35: the island's bank is taken across the legs square to the leg in, and a
	-- leg out leaving at more than that would be nearer the leg in than the bank's width says)
	DivergeDegrees = { 20, 35 },
	DivergeRadius = 150, -- studs
	-- The lead (`Road/TightHairpin.build`) keeps older road this much further from the leg out
	-- than the island's hand-back needs, for a road that was still bending into the shape.
	LeadMargin = 20, -- studs

	-- THE GRADE through the side by side run: the face's own (the height between where the legs
	-- run beside each other, over the road between them), never steeper than this. Gentle on
	-- purpose: the two legs' heights part by this grade times the road between them, and the
	-- island is the bank between them. At 0.075, 31 studs of island and 120 studs of side by
	-- side: 29 studs, 43 degrees at its steepest. The lobe (DR-17) brings the legs to `NeckGap`
	-- with about 240 studs of road between them there: at 0.05, 12 studs down 18, 34 degrees
	-- (0.075 would be 45), and the V keeps it under that further along.
	Grade = 0.05,
	-- Past the side by side run the grade follows the mountain as any section's does, aiming at
	-- the hillside this far ahead.
	FollowLook = 96, -- studs

	-- THE ISLAND: the ground between the legs is a bank from the upper leg's inner edge down
	-- to the lower one's, not the mountain. No runoff on that side of either leg. As the legs
	-- part, the bank hands back to the mountain: wholly the bank while the legs' edges are
	-- under `IslandFull` apart, wholly the mountain from `IslandGone` (by then each leg's own
	-- cut or fill, `Spline.Ground.BlendMax` at most, has room to reach it before the other's).
	IslandRunoff = 0, -- studs of grass on the island's side
	-- (two legs this near and this far apart in height would otherwise meet in a step: each
	-- leg's own cut or fill reaches the other's)
	IslandFull = 150, -- studs between the legs' edges
	IslandGone = 200,
	IslandMaxSlope = 45, -- degrees: a bank, never a wall (the tests' bar)
}
