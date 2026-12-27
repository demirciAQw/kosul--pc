import '../domain/question_card.dart';

/// Yedekleme/taşıma için JSON sözleşmesi (domain varlığını kirletmeden).
/// Görseller göreli yol olarak yazılır; yedek arşivi `media/` klasörünü de içerir.
extension QuestionCardJson on QuestionCard {
  Map<String, dynamic> toJson() => {
        'id': id,
        'status': status.name,
        'origin': origin.name,
        if (questionImage != null) 'questionImage': questionImage,
        if (solutionImage != null) 'solutionImage': solutionImage,
        if (solutionText != null) 'solutionText': solutionText,
        'sourceName': sourceName,
        if (bookId != null) 'bookId': bookId,
        if (contentNodeId != null) 'contentNodeId': contentNodeId,
        if (sessionId != null) 'sessionId': sessionId,
        if (mebNodeId != null) 'mebNodeId': mebNodeId,
        'subject': subject,
        if (testTotalQuestions != null) 'testTotalQuestions': testTotalQuestions,
        if (reason != null) 'reason': reason!.name,
        if (avgSecondsPerQuestion != null) 'avgSecondsPerQuestion': avgSecondsPerQuestion,
        'difficulty': difficulty,
        'isStarred': isStarred,
        if (note != null) 'note': note,
        'createdAt': createdAt.toUtc().toIso8601String(),
        if (questionNo != null) 'questionNo': questionNo,
        if (testLabel != null) 'testLabel': testLabel,
        if (mockExamId != null) 'mockExamId': mockExamId,
        if (reasonNote != null) 'reasonNote': reasonNote,
        if (topicText != null) 'topicText': topicText,
        if (correctAnswer != null) 'correctAnswer': correctAnswer,
        if (givenAnswer != null) 'givenAnswer': givenAnswer,
        if (hasPdfAnchor) ...{
          'pdfDocumentId': pdfDocumentId,
          'pdfPage': pdfPage,
          'pdfBox': [pdfBox!.left, pdfBox!.top, pdfBox!.right, pdfBox!.bottom],
        },
      };
}
