import ExcelJS from 'exceljs';
import PDFDocument from 'pdfkit';
import type { BatchSummaryRow } from '../types/domain.js';

export interface ReportKpiSummary {
  from: string;
  to: string;
  totalBatches: number;
  overdueCount: number;
  openDiscrepancyCount: number;
  avgLeadTimeJam: number | null;
  avgYieldPct: number | null;
  discrepancyRatePct: number;
}

export interface ReportDiscrepancyLog {
  batch_no: string;
  tahap: string;
  waktu_scan: string | Date;
  actor_name: string;
  approver_name: string | null;
  catatan: string | null;
}

export async function buildQccXlsxReport(
  kpi: ReportKpiSummary,
  batches: BatchSummaryRow[],
  discrepancyLogs: ReportDiscrepancyLog[],
): Promise<Buffer> {
  const wb = new ExcelJS.Workbook();
  wb.creator = 'PT Progress Diecast — QCC IMS';
  wb.created = new Date();

  // Sheet 1: Ringkasan KPI QCC
  const kpiSheet = wb.addWorksheet('Ringkasan KPI QCC');
  kpiSheet.columns = [
    { header: 'Metrik QCC', key: 'metric', width: 34 },
    { header: 'Nilai', key: 'value', width: 28 },
  ];
  kpiSheet.addRows([
    { metric: 'Periode Laporan', value: `${kpi.from} s.d. ${kpi.to}` },
    { metric: 'Total Batch', value: kpi.totalBatches },
    { metric: 'Batch Overdue (Aktif)', value: kpi.overdueCount },
    { metric: 'Selisih Terbuka (OPEN)', value: kpi.openDiscrepancyCount },
    {
      metric: 'Rata-rata Lead Time CLOSED (Jam)',
      value: kpi.avgLeadTimeJam ?? '-',
    },
    {
      metric: 'Rata-rata Yield OK (%) [Non-OPEN]',
      value: kpi.avgYieldPct !== null ? `${kpi.avgYieldPct}%` : '-',
    },
    { metric: 'Discrepancy Rate (%)', value: `${kpi.discrepancyRatePct}%` },
  ]);
  kpiSheet.getRow(1).font = { bold: true };

  // Sheet 2: Detail Batch
  const batchSheet = wb.addWorksheet('Detail Batch');
  batchSheet.columns = [
    { header: 'Batch No', key: 'batch_no', width: 16 },
    { header: 'Status', key: 'status', width: 16 },
    { header: 'Selisih', key: 'discrepancy_status', width: 12 },
    { header: 'RAW Part', key: 'raw_kode_part', width: 16 },
    { header: 'FG Part', key: 'fg_kode_part', width: 16 },
    { header: 'Qty Kirim', key: 'qty_kirim', width: 12 },
    { header: 'Qty Terima', key: 'qty_diterima', width: 12 },
    { header: 'Qty Jadi', key: 'qty_jadi', width: 12 },
    { header: 'Qty NG', key: 'qty_ng', width: 10 },
    { header: 'Qty Sisa', key: 'qty_sisa', width: 10 },
    { header: 'Total RAW Terhitung', key: 'total_raw_terhitung', width: 18 },
    { header: 'Selisih RAW', key: 'selisih_raw', width: 14 },
    { header: 'Yield (%)', key: 'yield_pct', width: 12 },
    { header: 'Lead Time (Jam)', key: 'lead_time_jam', width: 15 },
    { header: 'Overdue', key: 'is_overdue', width: 10 },
    { header: 'Sent At', key: 'sent_at', width: 22 },
  ];
  batchSheet.getRow(1).font = { bold: true };
  for (const b of batches) {
    batchSheet.addRow({
      batch_no: b.batch_no,
      status: b.status,
      discrepancy_status: b.discrepancy_status,
      raw_kode_part: b.raw_kode_part,
      fg_kode_part: b.fg_kode_part,
      qty_kirim: Number(b.qty_kirim),
      qty_diterima: b.qty_diterima !== null ? Number(b.qty_diterima) : null,
      qty_jadi: b.qty_jadi !== null ? Number(b.qty_jadi) : null,
      qty_ng: b.qty_ng !== null ? Number(b.qty_ng) : null,
      qty_sisa: b.qty_sisa !== null ? Number(b.qty_sisa) : null,
      total_raw_terhitung:
        b.total_raw_terhitung !== null ? Number(b.total_raw_terhitung) : null,
      selisih_raw: b.selisih_raw !== null ? Number(b.selisih_raw) : null,
      yield_pct:
        b.discrepancy_status === 'OPEN' || b.yield_pct === null
          ? null
          : Number(b.yield_pct),
      lead_time_jam: b.lead_time_jam !== null ? Number(b.lead_time_jam) : null,
      is_overdue: b.is_overdue ? 'YA' : 'TIDAK',
      sent_at: new Date(b.sent_at).toISOString(),
    });
  }

  // Sheet 3: Log Selisih & Approval
  const logSheet = wb.addWorksheet('Selisih & Approval');
  logSheet.columns = [
    { header: 'Batch No', key: 'batch_no', width: 16 },
    { header: 'Tahap', key: 'tahap', width: 20 },
    { header: 'Waktu', key: 'waktu_scan', width: 22 },
    { header: 'Pelapor / Aktor', key: 'actor_name', width: 22 },
    { header: 'Approver', key: 'approver_name', width: 22 },
    { header: 'Catatan', key: 'catatan', width: 48 },
  ];
  logSheet.getRow(1).font = { bold: true };
  for (const log of discrepancyLogs) {
    logSheet.addRow({
      batch_no: log.batch_no,
      tahap: log.tahap,
      waktu_scan: new Date(log.waktu_scan).toISOString(),
      actor_name: log.actor_name,
      approver_name: log.approver_name ?? '-',
      catatan: log.catatan ?? '',
    });
  }

  const arrayBuffer = await wb.xlsx.writeBuffer();
  return Buffer.from(arrayBuffer);
}

export async function buildQccPdfReport(
  kpi: ReportKpiSummary,
  batches: BatchSummaryRow[],
): Promise<Buffer> {
  return new Promise<Buffer>((resolve, reject) => {
    const chunks: Buffer[] = [];
    const doc = new PDFDocument({ size: 'A4', margin: 40 });
    doc.on('data', (chunk: Buffer) => chunks.push(chunk));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    doc
      .font('Helvetica-Bold')
      .fontSize(14)
      .text('Laporan Ringkas QCC — PT Progress Diecast', { align: 'center' });
    doc
      .font('Helvetica')
      .fontSize(9.5)
      .text(`Periode: ${kpi.from} s.d. ${kpi.to}`, { align: 'center' });
    doc.moveDown(1);

    doc.font('Helvetica-Bold').fontSize(11).text('Ringkasan KPI');
    doc.font('Helvetica').fontSize(9.5);
    doc.text(`• Total Batch            : ${kpi.totalBatches}`);
    doc.text(`• Batch Overdue          : ${kpi.overdueCount}`);
    doc.text(`• Selisih Terbuka (OPEN) : ${kpi.openDiscrepancyCount}`);
    doc.text(
      `• Rata-rata Lead Time    : ${kpi.avgLeadTimeJam !== null ? `${kpi.avgLeadTimeJam} jam` : '-'}`,
    );
    doc.text(
      `• Rata-rata Yield OK     : ${kpi.avgYieldPct !== null ? `${kpi.avgYieldPct}% (mengecualikan OPEN)` : '-'}`,
    );
    doc.text(`• Discrepancy Rate       : ${kpi.discrepancyRatePct}%`);
    doc.moveDown(1);

    doc.font('Helvetica-Bold').fontSize(11).text('Daftar Batch');
    doc.moveDown(0.4);
    doc.font('Helvetica').fontSize(8.5);

    if (batches.length === 0) {
      doc.text('Tidak ada data batch pada periode ini.');
    } else {
      for (const b of batches.slice(0, 60)) {
        const overdueTag = b.is_overdue ? ' [OVERDUE]' : '';
        const flagTag =
          b.discrepancy_status !== 'NONE'
            ? ` [${b.discrepancy_status}]`
            : '';
        doc.text(
          `${b.batch_no} | ${b.status}${flagTag}${overdueTag} | ${b.raw_kode_part} -> ${b.fg_kode_part} | Kirim: ${Number(b.qty_kirim)} | Jadi: ${b.qty_jadi !== null ? Number(b.qty_jadi) : '-'} | NG: ${b.qty_ng !== null ? Number(b.qty_ng) : '-'}`,
        );
      }
    }

    doc.end();
  });
}
