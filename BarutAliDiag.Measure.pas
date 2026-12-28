unit BarutAliDiag.Measure;

{ Biten olcumlerin degerleri ve iki olcumun karsilastirilmasi }

interface

type
  { Sira, Olcumler listesindeki sutun sirasiyla aynidir }
  TMetric = (mtSeconds, mtMemory, mtWorkingSet, mtHandles, mtGdi, mtUser,
    mtThreads, mtHttp, mtHttpMs, mtSql, mtSqlMs, mtErrors, mtFreezes,
    mtFreezeSec, mtCpu, mtPeakMemory);

  TMeasureResult = record
    No: Integer;
    EndTime: TDateTime;
    ExeName: string;
    ProcessEnded: Boolean;
    Values: array[TMetric] of Double; // bilinmiyorsa NaN
    function Text(AMetric: TMetric): string;
  end;

  TChange = (chNone, chBetter, chWorse);

  TCompareLine = record
    Name: string;
    Before, After: string;
    Diff: string;
    Percent: string;  // yuzde anlamsizsa bos
    Change: TChange;
  end;

function MetricName(AMetric: TMetric): string;
function CompareMeasures(const ABefore, AAfter: TMeasureResult): TArray<TCompareLine>;

implementation

uses
  System.SysUtils, System.Math, BarutAliDiag.Lang;

type
  TMetricInfo = record
    Name: string;
    Digits: Integer;
    Growth: Boolean;     // olcum sirasindaki artis: isaretli yazilir, yuzdesi yoktur
    Tolerance: Double;   // bundan kucuk fark iyilesme veya kotulesme sayilmaz
  end;

const
  { CPU'nun azalmasi tek basina iyi degildir, renklendirilmez }
  METRICS: array[TMetric] of TMetricInfo = (
    (Name: 'Duration (s)'; Digits: 1; Growth: False; Tolerance: 0.1),
    (Name: 'Memory growth (MB)'; Digits: 1; Growth: True; Tolerance: 1),
    (Name: 'WS growth (MB)'; Digits: 1; Growth: True; Tolerance: 1),
    (Name: 'Handle growth'; Digits: 0; Growth: True; Tolerance: 5),
    (Name: 'GDI growth'; Digits: 0; Growth: True; Tolerance: 5),
    (Name: 'USER growth'; Digits: 0; Growth: True; Tolerance: 5),
    (Name: 'Thread growth'; Digits: 0; Growth: True; Tolerance: 1),
    (Name: 'HTTP requests'; Digits: 0; Growth: False; Tolerance: 0),
    (Name: 'HTTP total (ms)'; Digits: 0; Growth: False; Tolerance: 20),
    (Name: 'SQL queries'; Digits: 0; Growth: False; Tolerance: 0),
    (Name: 'SQL total (ms)'; Digits: 0; Growth: False; Tolerance: 20),
    (Name: 'Error'; Digits: 0; Growth: False; Tolerance: 0),
    (Name: 'Freeze'; Digits: 0; Growth: False; Tolerance: 0),
    (Name: 'Freeze total (s)'; Digits: 1; Growth: False; Tolerance: 0.1),
    (Name: 'Average CPU (%)'; Digits: 1; Growth: False; Tolerance: MaxInt),
    (Name: 'Peak memory (MB)'; Digits: 1; Growth: False; Tolerance: 1));
  { Olcumler birbirinin aynisi cikmaz; oran bunun altindaysa fark sayilmaz }
  MIN_PERCENT = 5;

function MetricName(AMetric: TMetric): string;
begin
  Result := Tx(METRICS[AMetric].Name);
end;

function FormatValue(AValue: Double; ADigits: Integer; ASigned: Boolean): string;
begin
  if IsNan(AValue) then
    Exit('-');
  AValue := SimpleRoundTo(AValue, -ADigits); // -0,0 yazilmasin
  Result := Format('%.*f', [ADigits, AValue]);
  if ASigned and (AValue > 0) then
    Result := '+' + Result;
end;

function TMeasureResult.Text(AMetric: TMetric): string;
begin
  Result := FormatValue(Values[AMetric], METRICS[AMetric].Digits,
    METRICS[AMetric].Growth);
end;

function CompareMeasures(const ABefore, AAfter: TMeasureResult): TArray<TCompareLine>;
var
  M: TMetric;
  L: TCompareLine;
  A, B, D, Percent: Double;
begin
  Result := nil;
  for M := Low(TMetric) to High(TMetric) do
  begin
    A := ABefore.Values[M];
    B := AAfter.Values[M];
    L := Default(TCompareLine);
    L.Name := Tx(METRICS[M].Name);
    L.Before := ABefore.Text(M);
    L.After := AAfter.Text(M);
    if IsNan(A) or IsNan(B) then
      L.Diff := '-'
    else
    begin
      D := B - A;
      L.Diff := FormatValue(D, METRICS[M].Digits, True);
      Percent := 100;
      // yazilisi ayni olan iki degerin yuzdesi yaniltir
      if not METRICS[M].Growth and (A > 0) and (L.Before <> L.After) then
      begin
        Percent := D / A * 100;
        L.Percent := FormatValue(Percent, 0, True);
      end;
      if (Abs(D) > METRICS[M].Tolerance) and (Abs(Percent) >= MIN_PERCENT) then
        if D < 0 then
          L.Change := chBetter
        else
          L.Change := chWorse;
    end;
    Result := Result + [L];
  end;
end;

end.
