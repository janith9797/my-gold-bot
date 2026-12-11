
#include <Trade/Trade.mqh>

CTrade trade;

// ===== INPUT SETTINGS =====
input double RiskPercent = 0.25;
input double DailyLossLimit = 1.0;

input int FastEMA = 50;
input int SlowEMA = 200;
input int RSIPeriod = 14;
input int ATRPeriod = 14;

input double ATRMultiplier = 1.5;
input double RewardRisk = 2.0;

input ulong MagicNumber = 979797;
input int MaxDeviationPoints = 30;

// ===== GLOBAL VARIABLES =====
int fastHandle = INVALID_HANDLE;
int slowHandle = INVALID_HANDLE;
int rsiHandle = INVALID_HANDLE;
int atrHandle = INVALID_HANDLE;

datetime lastBar = 0;
double dayStartEquity = 0;
int currentDay = -1;

string dailyKey = "";

// ===== VOLUME DIGITS =====
int GetVolumeDigits(double step)
{
   for(int i = 0; i <= 8; i++)
   {
      if(MathAbs(step - NormalizeDouble(step, i)) < 0.00000001)
         return i;
   }
   return 8;
}

// ===== DAILY EQUITY BASELINE =====
void UpdateDailyBaseline()
{
   MqlDateTime tm;
   TimeToStruct(TimeCurrent(), tm);

   int today = tm.year * 10000 + tm.mon * 100 + tm.day;

   if(today != currentDay)
   {
      currentDay = today;

      dailyKey = StringFormat(
         "MGB_%I64d_%I64u_%d",
         AccountInfoInteger(ACCOUNT_LOGIN),
         MagicNumber,
         today
      );

      if(GlobalVariableCheck(dailyKey))
      {
         dayStartEquity = GlobalVariableGet(dailyKey);
      }
      else
      {
         dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
         GlobalVariableSet(dailyKey, dayStartEquity);
      }

      Print("Daily baseline equity: ", dayStartEquity);
   }
}

// ===== INITIALIZATION =====
int OnInit()
{
   // Only allow exact GOLD symbol
   if(_Symbol != "GOLD")
   {
      Print("ERROR: Attach EA to GOLD chart only.");
      return INIT_FAILED;
   }

   // Demo account protection
   ENUM_ACCOUNT_TRADE_MODE mode =
      (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);

   if(mode != ACCOUNT_TRADE_MODE_DEMO)
   {
      Print("DEMO ONLY: Real account trading is disabled.");
      return INIT_FAILED;
   }

   if(RiskPercent <= 0 || DailyLossLimit <= 0 ||
      ATRMultiplier <= 0 || RewardRisk <= 0)
   {
      Print("ERROR: Invalid risk settings.");
      return INIT_PARAMETERS_INCORRECT;
   }

   fastHandle = iMA(_Symbol, PERIOD_M30, FastEMA,
                    0, MODE_EMA, PRICE_CLOSE);

   slowHandle = iMA(_Symbol, PERIOD_M30, SlowEMA,
                    0, MODE_EMA, PRICE_CLOSE);

   rsiHandle = iRSI(_Symbol, PERIOD_M30,
                    RSIPeriod, PRICE_CLOSE);

   atrHandle = iATR(_Symbol, PERIOD_M30, ATRPeriod);

   if(fastHandle == INVALID_HANDLE ||
      slowHandle == INVALID_HANDLE ||
      rsiHandle == INVALID_HANDLE ||
      atrHandle == INVALID_HANDLE)
   {
      Print("ERROR: Indicator initialization failed.");
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(MaxDeviationPoints);
   trade.SetTypeFillingBySymbol(_Symbol);

   lastBar = iTime(_Symbol, PERIOD_M30, 0);

   UpdateDailyBaseline();

   Print("My GOLD Bot initialized. DEMO TEST ONLY.");

   return INIT_SUCCEEDED;
}

// ===== DEINITIALIZATION =====
void OnDeinit(const int reason)
{
   if(fastHandle != INVALID_HANDLE)
      IndicatorRelease(fastHandle);

   if(slowHandle != INVALID_HANDLE)
      IndicatorRelease(slowHandle);

   if(rsiHandle != INVALID_HANDLE)
      IndicatorRelease(rsiHandle);

   if(atrHandle != INVALID_HANDLE)
      IndicatorRelease(atrHandle);

   Comment("");
}

// ===== MAIN FUNCTION =====
void OnTick()
{
   UpdateDailyBaseline();

   if(dayStartEquity <= 0)
      return;

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);

   double lossLimit =
      dayStartEquity * (1.0 - DailyLossLimit / 100.0);

   if(equity <= lossLimit)
   {
      Comment("Daily loss limit reached. Trading stopped.");
      return;
   }

   // Process only once per new M30 candle
   datetime bar = iTime(_Symbol, PERIOD_M30, 0);

   if(bar == 0 || bar == lastBar)
      return;

   lastBar = bar;

   // Do not open another position on this symbol
   if(PositionSelect(_Symbol))
      return;

   double fast[], slow[], rsi[], atr[];

   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   ArraySetAsSeries(rsi, true);
   ArraySetAsSeries(atr, true);

   if(CopyBuffer(fastHandle, 0, 0, 3, fast) < 3)
      return;

   if(CopyBuffer(slowHandle, 0, 0, 3, slow) < 3)
      return;

   if(CopyBuffer(rsiHandle, 0, 0, 3, rsi) < 3)
      return;

   if(CopyBuffer(atrHandle, 0, 0, 3, atr) < 3)
      return;

   // Signals use closed candles
   bool buySignal =
      fast[1] > slow[1] &&
      rsi[2] <= 50 &&
      rsi[1] > 50;

   bool sellSignal =
      fast[1] < slow[1] &&
      rsi[2] >= 50 &&
      rsi[1] < 50;

   if(!buySignal && !sellSignal)
      return;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   if(ask <= 0 || bid <= 0)
      return;

   ENUM_ORDER_TYPE orderType =
      buySignal ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

   double entry = buySignal ? ask : bid;

   double slDistance = atr[1] * ATRMultiplier;

   if(slDistance <= 0)
      return;

   // Respect broker minimum stop distance
   long stopsLevel =
      SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);

   double minimumDistance = stopsLevel * _Point;

   if(slDistance < minimumDistance)
      slDistance = minimumDistance;

   double sl = buySignal
      ? entry - slDistance
      : entry + slDistance;

   double tp = buySignal
      ? entry + slDistance * RewardRisk
      : entry - slDistance * RewardRisk;

   int priceDigits =
      (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   sl = NormalizeDouble(sl, priceDigits);
   tp = NormalizeDouble(tp, priceDigits);

   // Calculate actual estimated loss per one lot
   double oneLotProfit = 0;

   if(!OrderCalcProfit(orderType, _Symbol, 1.0,
                       entry, sl, oneLotProfit))
   {
      Print("OrderCalcProfit failed: ", GetLastError());
      return;
   }

   double lossPerLot = MathAbs(oneLotProfit);

   if(oneLotProfit >= 0 || lossPerLot <= 0)
      return;

   double riskMoney = equity * RiskPercent / 100.0;

   double rawLots = riskMoney / lossPerLot;

   double minLot =
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   double maxLot =
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);

   double step =
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(step <= 0 || minLot <= 0 || maxLot <= 0)
      return;

   // Never increase volume to force minimum lot
   double lots = MathFloor(rawLots / step) * step;

   if(lots < minLot)
   {
      Print("Trade skipped: minimum lot exceeds risk limit.");
      return;
   }

   lots = MathMin(lots, maxLot);

   int volumeDigits = GetVolumeDigits(step);

   lots = NormalizeDouble(lots, volumeDigits);

   if(lots < minLot || lots <= 0)
      return;

   // Send trade
   bool sent = false;

   if(buySignal)
   {
      sent = trade.Buy(
         lots, _Symbol, 0, sl, tp, "My GOLD Bot BUY"
      );
   }
   else if(sellSignal)
   {
      sent = trade.Sell(
         lots, _Symbol, 0, sl, tp, "My GOLD Bot SELL"
      );
   }

   if(!sent)
   {
      Print("Trade failed. Retcode: ",
            trade.ResultRetcode(),
            " - ",
            trade.ResultRetcodeDescription());
   }
   else
   {
      Print("Trade request result: ",
            trade.ResultRetcode(),
            " - ",
            trade.ResultRetcodeDescription());
   }
}
