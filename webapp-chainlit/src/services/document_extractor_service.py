"""
Text extraction service for attached documents (PDF, DOCX, TXT, MD).

Provides file type validation, page counting and text extraction
for use in the AI agent's context.
"""

import os

try:
    import fitz  # pymupdf
except ImportError:
    fitz = None

try:
    from docx import Document
except ImportError:
    Document = None


class DocumentExtractionError(Exception):
    """Exception raised when document extraction fails."""
    pass


_MIME_TEXT_MARKDOWN = "text/markdown"
# Extension → canonical MIME map, used as a fallback when the OS does not have
# the type registered (common on Windows with .docx).
_EXT_TO_MIME: dict[str, str] = {
    ".pdf": "application/pdf",
    ".docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    ".txt": "text/plain",
    ".md": _MIME_TEXT_MARKDOWN,
    ".markdown": _MIME_TEXT_MARKDOWN,
}


class DocumentExtractorService:
    """
    Document text extraction service.

    Supports: PDF, DOCX, TXT, MD
    Validations: file type, maximum pages / characters
    """

    _PDF_MIME = "application/pdf"
    _DOCX_MIME = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    _TEXT_PLAIN_MIME = "text/plain"
    _TEXT_MARKDOWN_MIME = _MIME_TEXT_MARKDOWN
    _TEXT_X_MARKDOWN_MIME = "text/x-markdown"
    _TEXT_MIME_TYPES = {_TEXT_PLAIN_MIME, _TEXT_MARKDOWN_MIME, _TEXT_X_MARKDOWN_MIME}

    # Supported MIME types (includes alternative variants)
    SUPPORTED_TYPES = {
        _PDF_MIME: ".pdf",
        _DOCX_MIME: ".docx",
        _TEXT_PLAIN_MIME: ".txt",
        _TEXT_MARKDOWN_MIME: ".md",
        _TEXT_X_MARKDOWN_MIME: ".md",
    }

    def __init__(self, max_pages: int = 20, max_chars: int = 100_000):
        """
        Initializes the service.

        Args:
            max_pages: Maximum number of pages for PDF/DOCX (default: 20)
            max_chars: Maximum number of characters for TXT/MD (default: 100,000)
        """
        self.max_pages = max_pages
        self.max_chars = max_chars

    @classmethod
    def from_settings(cls, settings):
        """
        Creates an instance using the app configuration.

        Args:
            settings: Settings singleton object

        Returns:
            DocumentExtractorService
        """
        max_pages = int(
            os.environ.get(
                "MAX_ATTACHMENT_PAGES",
                getattr(settings, "MAX_ATTACHMENT_PAGES", "20")
            )
        )
        max_chars = int(
            os.environ.get(
                "MAX_ATTACHMENT_CHARS",
                getattr(settings, "MAX_ATTACHMENT_CHARS", "100000")
            )
        )
        return cls(max_pages=max_pages, max_chars=max_chars)

    def extract(
        self, file_bytes: bytes, mime_type: str, filename: str
    ) -> dict:
        """
        Extracts text from a document.

        Args:
            file_bytes: File content in bytes
            mime_type: MIME type of the file
            filename: File name (for error messages)

        Returns:
            dict with keys: {text, page_count, char_count, filename}

        Raises:
            DocumentExtractionError: If the type is not supported, exceeds pages/chars,
                                    or extraction fails.
        """
        # Extension fallback: on Windows some MIME types are not registered
        # (e.g. .docx → application/octet-stream). We resolve by extension.
        resolved_mime = self._resolve_mime(mime_type, filename)

        if resolved_mime not in self.SUPPORTED_TYPES:
            supported_exts = ", ".join(sorted(set(self.SUPPORTED_TYPES.values())))
            raise DocumentExtractionError(
                f"Unsupported file type: {filename}. "
                f"Accepted formats: {supported_exts}."
            )

        extractor = self._resolve_extractor(resolved_mime)
        try:
            return extractor(file_bytes, filename)
        except DocumentExtractionError:
            raise
        except Exception as e:
            raise DocumentExtractionError(
                f"Error processing {filename}: {str(e)}"
            )

    def _resolve_extractor(self, resolved_mime: str):
        """Resolves the extractor method for the canonical MIME type."""
        if resolved_mime == self._PDF_MIME:
            return self._extract_pdf
        if resolved_mime == self._DOCX_MIME:
            return self._extract_docx
        if resolved_mime in self._TEXT_MIME_TYPES:
            return self._extract_text_plain
        raise DocumentExtractionError(
            f"MIME type not supported for extraction: {resolved_mime}"
        )

    @staticmethod
    def _resolve_mime(mime_type: str, filename: str) -> str:
        """
        Returns the canonical MIME type.

        If the received MIME type is generic (octet-stream, empty, etc.) or is not
        in SUPPORTED_TYPES, it tries to resolve it from the file name
        extension.
        """
        if mime_type in DocumentExtractorService.SUPPORTED_TYPES:
            return mime_type

        ext = os.path.splitext(filename.lower())[1]
        return _EXT_TO_MIME.get(ext, mime_type)

    def _extract_pdf(self, file_bytes: bytes, filename: str) -> dict:
        """Extracts text from a PDF."""
        if fitz is None:
            raise DocumentExtractionError(
                "pymupdf is not installed. Install it with: pip install pymupdf"
            )

        try:
            pdf_doc = fitz.open(stream=file_bytes, filetype="pdf")
        except Exception as e:
            raise DocumentExtractionError(
                f"The PDF {filename} is corrupted or invalid: {str(e)}"
            )

        page_count = len(pdf_doc)

        # Validate the number of pages
        if page_count > self.max_pages:
            pdf_doc.close()
            raise DocumentExtractionError(
                f"The PDF has {page_count} pages, but the maximum allowed "
                f"is {self.max_pages}. Please upload a shorter document."
            )

        # Extract text
        text_parts = []
        for page_num in range(page_count):
            page = pdf_doc[page_num]
            text = page.get_text()
            if text.strip():
                text_parts.append(text)

        pdf_doc.close()

        text = "\n".join(text_parts)
        char_count = len(text)

        return {
            "text": text,
            "page_count": page_count,
            "char_count": char_count,
            "filename": filename,
        }

    def _extract_docx(self, file_bytes: bytes, filename: str) -> dict:
        """Extracts text from a DOCX (paragraphs, tables, headers and footers)."""
        if Document is None:
            raise DocumentExtractionError(
                "python-docx is not installed. Install it with: pip install python-docx"
            )

        import io

        try:
            doc = Document(io.BytesIO(file_bytes))
        except Exception as e:
            raise DocumentExtractionError(
                f"The DOCX {filename} is corrupted or invalid: {str(e)}"
            )

        # Count pages (approximate: DOCX has no defined concept of "page")
        # Heuristic: 50 paragraphs ≈ 1 page
        page_estimate = max(1, len(doc.paragraphs) // 50)

        if page_estimate > self.max_pages:
            raise DocumentExtractionError(
                f"The DOCX appears to have ~{page_estimate} pages (estimated maximum), "
                f"but the maximum allowed is {self.max_pages}."
            )

        text_parts: list[str] = []
        self._append_sections_text(doc, text_parts)
        self._append_paragraphs_text(doc, text_parts)
        self._append_tables_text(doc, text_parts)

        text = "\n".join(text_parts)
        char_count = len(text)

        return {
            "text": text,
            "page_count": page_estimate,
            "char_count": char_count,
            "filename": filename,
        }

    @staticmethod
    def _append_sections_text(doc, text_parts: list[str]) -> None:
        """Appends text from the headers and footers of all sections."""
        for section in doc.sections:
            for hdr_para in section.header.paragraphs:
                stripped = hdr_para.text.strip()
                if stripped:
                    text_parts.append(stripped)
            for ftr_para in section.footer.paragraphs:
                stripped = ftr_para.text.strip()
                if stripped:
                    text_parts.append(stripped)

    @staticmethod
    def _append_paragraphs_text(doc, text_parts: list[str]) -> None:
        """Appends useful text from the document body paragraphs."""
        for para in doc.paragraphs:
            stripped = para.text.strip()
            if stripped:
                text_parts.append(stripped)

    @staticmethod
    def _append_tables_text(doc, text_parts: list[str]) -> None:
        """Appends table text, joining non-empty cells per row."""
        for table in doc.tables:
            for row in table.rows:
                row_cells = [
                    cell.text.strip()
                    for cell in row.cells
                    if cell.text.strip()
                ]
                if row_cells:
                    text_parts.append(" | ".join(row_cells))

    def _extract_text_plain(self, file_bytes: bytes, filename: str) -> dict:
        """Extracts text from plain text files (TXT, MD)."""
        # Decode with UTF-8; fall back to latin-1 if there are invalid bytes
        try:
            text = file_bytes.decode("utf-8")
        except UnicodeDecodeError:
            text = file_bytes.decode("latin-1")

        char_count = len(text)

        if char_count > self.max_chars:
            raise DocumentExtractionError(
                f"{filename} exceeds the limit of {self.max_chars:,} characters "
                f"({char_count:,} characters). Please upload a shorter version."
            )

        return {
            "text": text,
            "page_count": 1,
            "char_count": char_count,
            "filename": filename,
        }
