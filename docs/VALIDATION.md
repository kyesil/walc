# How the results are checked

Every calculation core has automated tests against published problems, hand calculations or the reference output of EPANET. Run them with the commands in [DEVELOPMENT.md](DEVELOPMENT.md). Tests that do not match a published value are kept and marked as known deviations.

## Pipe network

The app runs the EPANET 2.3.5 engine.

| Check | Result |
| --- | --- |
| EPANET's own Net1 example, value by value | largest difference 0.00003 ft |
| Net1, Net2, Net3: flow and mass balance | pass |
| Export to INP, import, solve again | head within 0.0001 m on Net1 and Net2, 0.00015 m on Net3; flow on Net3 within 0.11 % |
| Single pipe core against EPANET, turbulent flow | within 1.26 % |
| Published network and NPSH problems | typically within 0.75 %, worst 1.70 % |

The largest deviation in pressure is the inlet pressure of a 15 km petrol pipeline that climbs 200 m: 1769.9 kPa here, 1800.5 kPa in the reference. A 0.72 % difference in the friction factor grows along the line.

Small differences are expected. For Darcy-Weisbach, EPANET uses the Swamee-Jain approximation instead of the full Colebrook-White equation, and it takes gravity as 32.2 ft/s². The tests allow 2 % for turbulent and 1 % for laminar flow.

Thirteen more published problems were rebuilt and five in part. Most agree within 1.5 %; a few printed values differ more (up to 3 % in flow, 9 % in friction factor, 25 % in a Reynolds number the source only gives roughly), and the tests list them.

Orifice loss in the network follows published correlations for sharp, rounded, bevelled and thick plates and was compared with about 1,000 published values. 74 % match to the last printed digit. Most of the others are within 2 %, the largest differences are 4 % for bevelled and rounded plates and 11 % for thick plates at a small bore.

## Gas

| Case | Deviation | Reason |
| --- | --- | --- |
| Hydrogen line | about 5 to 6 % | The published roughness and friction factor do not agree with each other. The formula gives 0.1885 kg/s, the publication 0.200 kg/s. |
| A case near choked flow (99.4 %) | 1.5 % allowed | Outlet pressure is very sensitive close to choking. |
| Chart-based air case | 0.3 to 2 % | The reference used a different standard temperature. |

Three published cases had typing errors in their inputs and are tested with corrected values; the tests say which. Looped gas networks are not supported, so those cases are not tested.

## Single pipe, pump, channel, tank

Published examples for pressure drop, flow, diameter and length pass, apart from a few recorded deviations of up to 0.61 %. Three single-pipe examples could not be rebuilt, because the source leaves out inputs. Pump, NPSH, partly full pipe and tank examples are tested as well.

Valve and gas-mixture formulas (added in 1.0) are tested against hand calculations from the standard equations, not against published worked examples.

## Not checked

- No real phone or tablet has been used for testing.
- The iOS app has never been built.
- 23 further published network problems could not be rebuilt, because the source leaves out pipe lengths, diameters or pump curves.

Found a result you disagree with? [Open an issue](https://github.com/kyesil/walc/issues/new/choose) with the inputs and the source of the expected value.
