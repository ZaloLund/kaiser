# Kaiser

Paper-trading experiment for Solana memecoins. **Fake money only**: it never connects to a wallet, never signs anything,
never buys or sells. It only watches public blockchain data and writes down what a copy *would* have done.

- `tools/kaiser_radar.ps1` – listens (websocket) to a list of wallets and logs their swaps.
- `tools/kaiser_copia.ps1` – simulates copying each buy at 3 speeds and 2 exit rules, with fees and slippage.
- `tools/kaiser_resumen.ps1`, `tools/kaiser_ranking.ps1` – summary and wallet ranking of the simulated copies.

The wallet list, results and API keys are not in this repo.
