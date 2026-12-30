"""Generate synthetic XLSX cases without Excel or third-party dependencies."""
from pathlib import Path
import sys
from zipfile import ZipFile, ZIP_DEFLATED
from xml.etree.ElementTree import Element, SubElement, tostring


def make_workbook(path, duplicate=False, positions=(2, 1, 3)):
    workbook = Element("workbook", {"xmlns:r": "http://schemas.openxmlformats.org/officeDocument/2006/relationships"})
    sheets = SubElement(workbook, "sheets")
    SubElement(sheets, "sheet", {"name": "Visible week", "sheetId": "1", "r:id": "rId1"})
    SubElement(sheets, "sheet", {"name": "Hidden old week", "sheetId": "2", "r:id": "rId2", "state": "hidden"})
    rels = Element("Relationships")
    for i in (1, 2):
        SubElement(rels, "Relationship", {"Id": f"rId{i}", "Target": f"worksheets/sheet{i}.xml"})
    shared = Element("sst")
    for value in ("Position", "Rail Name", "Romance", "Faith Favorites", "Leaving Soon", "Dynamic"):
        SubElement(SubElement(shared, "si"), "t").text = value
    sheet = Element("worksheet")
    data = SubElement(sheet, "sheetData")

    def row(index, values):
        el = SubElement(data, "row", {"r": str(index)})
        for column, (kind, value) in values.items():
            cell = SubElement(el, "c", {"r": f"{column}{index}", "t": kind})
            if kind == "inlineStr":
                SubElement(SubElement(cell, "is"), "t").text = str(value)
            else:
                SubElement(cell, "v").text = str(value)

    row(1, {"A": ("s", 0), "B": ("s", 1), **{chr(67+i): ("inlineStr", f"#{i+1} Title") for i in range(6)}})
    row(2, {"A": ("n", positions[0]), "B": ("s", 3), "C": ("inlineStr", "Alpha & Beta"), "D": ("inlineStr", "  Second Title  "), "I": ("inlineStr", "IGNORE THIS EXTRA")})
    row(3, {"A": ("n", positions[0] if duplicate else positions[1]), "B": ("s", 2), "C": ("inlineStr", "First Title")})
    row(4, {"A": ("n", positions[2]), "B": ("s", 4), "C": ("s", 5)})
    row(5, {"B": ("inlineStr", "Section marker")})
    with ZipFile(path, "w", ZIP_DEFLATED) as archive:
        archive.writestr("xl/workbook.xml", tostring(workbook))
        archive.writestr("xl/_rels/workbook.xml.rels", tostring(rels))
        archive.writestr("xl/sharedStrings.xml", tostring(shared))
        archive.writestr("xl/worksheets/sheet1.xml", tostring(sheet))
        archive.writestr("xl/worksheets/sheet2.xml", tostring(sheet))


directory = Path(sys.argv[1])
directory.mkdir(parents=True, exist_ok=True)
make_workbook(directory / "valid.xlsx")
make_workbook(directory / "duplicate.xlsx", duplicate=True)
make_workbook(directory / "shift_gaps.xlsx", positions=(5, 1, 9))
make_workbook(directory / "no_shift.xlsx", positions=(5, 2, 9))
make_workbook(directory / "shift_overflow.xlsx", positions=(2, 1, 1000))

from zipfile import ZIP_STORED
with ZipFile(directory / "valid.xlsx") as source, ZipFile(directory / "invalid_reference.xlsx", "w", ZIP_DEFLATED) as target:
    for entry in source.infolist():
        content = source.read(entry.filename)
        if entry.filename == "xl/worksheets/sheet1.xml":
            content = content.replace(b'r="A1"', b'r="' + b"A" * 1000 + b'1"')
        target.writestr(entry.filename, content)

for filename, old, new in [
    ("invalid_shared_string.xlsx", b'<c r="B3" t="s"><v>2</v></c>', b'<c r="B3" t="s"><v>999</v></c>'),
    ("duplicate_headers.xlsx", b'#6 Title', b'Rail Name'),
]:
    with ZipFile(directory / "valid.xlsx") as source, ZipFile(directory / filename, "w", ZIP_DEFLATED) as target:
        for entry in source.infolist():
            content = source.read(entry.filename)
            if entry.filename == "xl/worksheets/sheet1.xml":
                assert old in content, (filename, old)
                content = content.replace(old, new, 1)
            target.writestr(entry.filename, content)
