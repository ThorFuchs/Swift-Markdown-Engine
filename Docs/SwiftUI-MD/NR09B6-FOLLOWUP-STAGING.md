# NR09B.6 follow-up staging — independent RED scopes

This separate stacked draft is owner-requested parallel preparation.
Its exact base is B.6a GREEN candidate
2488d48834f9592eafb26f1f01c3efec7b1a698c, tree
b31150dffab2c8210d10b254c706596e09f10b19.
B.6a portable GREEN and independent donor evidence must close before
admitting these descendants. Do not advance PR #15, merge/release
or treat staging compilation as accepted implementation.

Three independently reviewable commits:
- B.6b.1 table geometry, 4faa12778899cff55d3d4e4fcbd055f4a882b83f:
  three portable methods, actual backend identities, local table/row/cell
  paint, odd body ordinal and physical source alignment.
- B.6b.2 marker formatting/native rendering, 5f3fb3a7ac2c14529bf04ef4a9e7d1ebfd602a9b:
  two portable and two native methods, typed counter/shape request,
  exact font and checkbox paint, actual pixel witnesses.
- B.6b.3 horizontal paragraph geometry, 18ec04088bb191a4945f8f29e90a39b4cd6436a9:
  two portable and two native methods, direct parent alignment,
  fixed first-line indent and controlled native ink positions.
This final qualification commit adds explicit fixture bounds checks and
unambiguous tuple handling (no change to witness criteria), exact RED
verifier and script. Previous root/native tests, pins and donor remain
unchanged; previous GREEN checker retains its 83/65/15 inventory.

Linux expected: 90 root starts, 83 previous passes and seven exact
new scaffold failures. Hosted macOS remains toolchain HOLD.
Owner Mac expected: 90 portable starts (83 pass, 7 RED), 69 native
starts (65 pass, 4 RED), 15 donor starts/passes = 174 total,
163 prior passes + 11 expected RED. Run exact
Scripts/qualify-nr09b6-next-red.sh EXPECTED_SHA only once base
qualification is independently accepted. Prior typography, paint,
reading-width, leading and 35 existing PNG witnesses rechecked.
Missing logs, unexpected method failures or compile/toolchain
failure are HOLD, not RED. No new PNGs expected from nil scaffolds.
Future GREEN witnesses require actual table composition, native
marker/paragraph images and appropriate donor emission witnesses;
do not infer native table support from logical rows or vice versa.
Mixed-line/attachment geometry, general bidi/justify/indent reflow,
inside/outside marker placement, full rich integration, iOS floor
and cross-renderer parity remain explicitly gated. NR09B-C01 and
the historical missing B.4b RED2 archive remain recorded.
