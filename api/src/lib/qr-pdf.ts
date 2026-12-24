import PDFDocument from 'pdfkit';
import QRCode from 'qrcode';

export type QrPdfLayout = 'label_50x50' | 'a4_grid';

export interface QrLabelInput {
  batchNo: string;
  /** SATU-SATUNYA payload yang dienkode ke dalam QR Code (UUID acak). */
  qrToken: string;
  rawKodePart: string;
  fgKodePart: string;
}

const MM_TO_PT = 72 / 25.4;

function mm(value: number): number {
  return value * MM_TO_PT;
}

async function generateQrPngBuffer(qrToken: string): Promise<Buffer> {
  return QRCode.toBuffer(qrToken, {
    type: 'png',
    errorCorrectionLevel: 'M',
    margin: 2,
    width: 320,
  });
}

function drawSingleLabel(
  doc: PDFKit.PDFDocument,
  qrPng: Buffer,
  input: QrLabelInput,
  originX: number,
  originY: number,
): void {
  const size = mm(50);

  doc
    .save()
    .lineWidth(0.5)
    .strokeColor('#CCCCCC')
    .rect(originX, originY, size, size)
    .stroke();

  // Header
  doc
    .font('Helvetica-Bold')
    .fontSize(6.5)
    .fillColor('#111111')
    .text('PT PROGRESS DIECAST — QCC IMS', originX + mm(2), originY + mm(2.5), {
      width: size - mm(4),
      align: 'center',
    });

  // QR Code (30x30 mm, payload HANYA qr_token)
  const qrSize = mm(30);
  const qrX = originX + (size - qrSize) / 2;
  const qrY = originY + mm(6.5);
  doc.image(qrPng, qrX, qrY, { width: qrSize, height: qrSize });

  // Fallback teks batch_no (besar & tegas)
  doc
    .font('Helvetica-Bold')
    .fontSize(9.5)
    .fillColor('#000000')
    .text(input.batchNo, originX + mm(2), originY + mm(37.5), {
      width: size - mm(4),
      align: 'center',
    });

  // Info bantu visual ringkas (tidak di dalam QR)
  doc
    .font('Helvetica')
    .fontSize(5.5)
    .fillColor('#444444')
    .text(
      `${input.rawKodePart} -> ${input.fgKodePart}`,
      originX + mm(2),
      originY + mm(43.5),
      {
        width: size - mm(4),
        align: 'center',
        ellipsis: true,
      },
    );

  doc.restore();
}

export async function buildQrLabelPdf(
  input: QrLabelInput,
  layout: QrPdfLayout = 'label_50x50',
): Promise<Buffer> {
  const qrPng = await generateQrPngBuffer(input.qrToken);

  return new Promise<Buffer>((resolve, reject) => {
    const chunks: Buffer[] = [];
    const doc =
      layout === 'label_50x50'
        ? new PDFDocument({
            size: [mm(50), mm(50)],
            margin: 0,
            autoFirstPage: true,
          })
        : new PDFDocument({
            size: 'A4',
            margin: mm(10),
            autoFirstPage: true,
          });

    doc.on('data', (chunk: Buffer) => chunks.push(chunk));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    if (layout === 'label_50x50') {
      drawSingleLabel(doc, qrPng, input, 0, 0);
    } else {
      // Kisi 3 kolom x 5 baris label 50x50 mm di atas A4
      const cols = 3;
      const rows = 5;
      const gap = mm(5);
      const startX = mm(25);
      const startY = mm(12);
      const size = mm(50);

      for (let r = 0; r < rows; r++) {
        for (let col = 0; col < cols; col++) {
          drawSingleLabel(
            doc,
            qrPng,
            input,
            startX + col * (size + gap),
            startY + r * (size + gap),
          );
        }
      }
    }

    doc.end();
  });
}
